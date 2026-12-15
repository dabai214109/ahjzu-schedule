#!/usr/bin/env bash
# 在 CI 中定制 Capacitor 生成的 Android 工程：应用名 / 图标 / 版本号
# 由 .github/workflows/build-android.yml 在 `npx cap add android` 之后调用
set -euo pipefail

APP="android-app/android"
RES="$APP/app/src/main/res"
ICONS="android-app/icons"

echo "==> 应用名称"
sed -i 's|<string name="app_name">[^<]*</string>|<string name="app_name">我的课表</string>|' \
  "$RES/values/strings.xml"

echo "==> 替换启动图标"
for D in mdpi hdpi xhdpi xxhdpi xxxhdpi; do
  cp "$ICONS/mipmap-$D/ic_launcher.png"            "$RES/mipmap-$D/ic_launcher.png"
  cp "$ICONS/mipmap-$D/ic_launcher_round.png"      "$RES/mipmap-$D/ic_launcher_round.png"
  cp "$ICONS/mipmap-$D/ic_launcher_foreground.png" "$RES/mipmap-$D/ic_launcher_foreground.png"
done

echo "==> 自适应图标（蓝色背景 + 白色前景）"
cat > "$RES/mipmap-anydpi-v26/ic_launcher.xml" <<'EOF'
<?xml version="1.0" encoding="utf-8"?>
<adaptive-icon xmlns:android="http://schemas.android.com/apk/res/android">
    <background android:drawable="@color/ic_launcher_background"/>
    <foreground android:drawable="@mipmap/ic_launcher_foreground"/>
</adaptive-icon>
EOF
cp "$RES/mipmap-anydpi-v26/ic_launcher.xml" "$RES/mipmap-anydpi-v26/ic_launcher_round.xml"

# 覆盖 Capacitor 模板自带的背景色定义（不能新建文件，否则资源重名）
cat > "$RES/values/ic_launcher_background.xml" <<'EOF'
<?xml version="1.0" encoding="utf-8"?>
<resources>
    <color name="ic_launcher_background">#3B82F6</color>
</resources>
EOF

# 版本号唯一来源是 android-app/VERSION，这里只是把它换算后写进 gradle
VERSION_NAME="$(node .github/scripts/version.js --name)"
VERSION_CODE="$(node .github/scripts/version.js --code)"
echo "==> 版本号 v${VERSION_NAME}（versionCode ${VERSION_CODE}）"
sed -i "s|versionCode [0-9][0-9]*|versionCode ${VERSION_CODE}|" "$APP/app/build.gradle"
sed -i "s|versionName \"[^\"]*\"|versionName \"${VERSION_NAME}\"|" "$APP/app/build.gradle"
grep -n 'versionCode\|versionName' "$APP/app/build.gradle" | head -2

echo "==> 注册原生 WebView 插件（课表响应捕获）"
cp .github/android-plugin/KcbWebviewPlugin.java "$APP/app/src/main/java/com/dabai/kcb/"
cp .github/android-plugin/MainActivity.java     "$APP/app/src/main/java/com/dabai/kcb/MainActivity.java"

echo "==> 追加 androidx.webkit（文档开始注入 JS，用于拦截课表接口响应）"
if ! grep -q "androidx.webkit:webkit" "$APP/app/build.gradle"; then
  sed -i 's|^dependencies {|dependencies {\n    implementation "androidx.webkit:webkit:1.11.0"|' "$APP/app/build.gradle"
fi
grep -n "androidx.webkit" "$APP/app/build.gradle" || true

echo "==> 允许明文 HTTP（学校系统是 http://，Android 9+ 默认拦截）"
# 实测：SSO 登录成功后 302 到 http://portal.ahjzu.edu.cn/user/simpleSSOLogin?ticket=...
# 被系统拦成 net::ERR_CLEARTEXT_NOT_PERMITTED —— 不加这个配置，App 根本进不去门户。
MANIFEST="$APP/app/src/main/AndroidManifest.xml"
if ! grep -q 'usesCleartextTraffic' "$MANIFEST"; then
  sed -i 's|<application|<application android:usesCleartextTraffic="true"|' "$MANIFEST"
fi
grep -n 'usesCleartextTraffic' "$MANIFEST" | head -2

echo "==> 白名单式网络安全配置（只放行学校域名/内网段，其余仍要求 HTTPS）"
mkdir -p "$RES/xml"
cat > "$RES/xml/network_security_config.xml" <<'EOF'
<?xml version="1.0" encoding="utf-8"?>
<network-security-config>
    <base-config cleartextTrafficPermitted="false" />
    <!-- 学校入口：WebVPN 新格式 + 门户 + 研究生系统 -->
    <domain-config cleartextTrafficPermitted="true">
        <domain includeSubdomains="true">portal.ahjzu.edu.cn</domain>
        <domain includeSubdomains="true">webvpn.ahjzu.edu.cn</domain>
        <domain includeSubdomains="true">sso.webvpn.ahjzu.edu.cn</domain>
        <domain includeSubdomains="true">http-sso-ahjzu-edu-cn-80.webvpn.ahjzu.edu.cn</domain>
        <domain includeSubdomains="true">http-219-231-15-133-80.webvpn.ahjzu.edu.cn</domain>
        <domain includeSubdomains="true">219.231.15.133</domain>
        <domain includeSubdomains="true">gmis5.ahjzu.edu.cn</domain>
    </domain-config>
</network-security-config>
EOF
if ! grep -q 'networkSecurityConfig' "$MANIFEST"; then
  sed -i 's|<application|<application android:networkSecurityConfig="@xml/network_security_config"|' "$MANIFEST"
fi
grep -n 'networkSecurityConfig' "$MANIFEST" | head -2

echo "==> 定制完成"
