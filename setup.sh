#!/usr/bin/env bash
set -euo pipefail
J=android/app/src/main/java/com/lumen/agent
R=android/app/src/main/res

cat > package.json <<'EOF'
{"name":"lumen-android","private":true,"dependencies":{"@capacitor/core":"^6.2.0","@capacitor/android":"^6.2.0","@capacitor/cli":"^6.2.0"}}
EOF
cat > capacitor.config.json <<'EOF'
{"appId":"com.lumen.agent","appName":"Lumen AI","webDir":"www","server":{"url":"https://lumen-assistant.floot.app","androidScheme":"https"}}
EOF
mkdir -p www && echo '<!doctype html><title>Lumen</title>' > www/index.html

npm install --no-audit --no-fund
npx cap add android

mkdir -p "$J" "$R/xml" "$R/values"

cat > "$R/values/lumen.xml" <<'EOF'
<resources><string name="lumen_a11y_desc">Lumen AI phone control</string></resources>
EOF

cat > "$R/xml/accessibility_service_config.xml" <<'EOF'
<?xml version="1.0" encoding="utf-8"?>
<accessibility-service xmlns:android="http://schemas.android.com/apk/res/android"
    android:accessibilityEventTypes="typeAllMask"
    android:accessibilityFeedbackType="feedbackGeneric"
    android:accessibilityFlags="flagDefault|flagRetrieveInteractiveWindows|flagIncludeNotImportantViews"
    android:canRetrieveWindowContent="true"
    android:canPerformGestures="true"
    android:canTakeScreenshot="true"
    android:notificationTimeout="100"
    android:description="@string/lumen_a11y_desc" />
EOF

cat > "$R/xml/device_admin.xml" <<'EOF'
<?xml version="1.0" encoding="utf-8"?>
<device-admin xmlns:android="http://schemas.android.com/apk/res/android">
    <uses-policies><force-lock /></uses-policies>
</device-admin>
EOF

cat > "$J/LumenAdminReceiver.java" <<'EOF'
package com.lumen.agent;

import android.app.admin.DeviceAdminReceiver;

public class LumenAdminReceiver extends DeviceAdminReceiver {}
EOF

cat > "$J/LumenAccessibilityService.java" <<'EOF'
package com.lumen.agent;

import android.accessibilityservice.AccessibilityService;
import android.accessibilityservice.GestureDescription;
import android.content.Intent;
import android.graphics.Path;
import android.os.Bundle;
import android.view.accessibility.AccessibilityEvent;
import android.view.accessibility.AccessibilityNodeInfo;

public class LumenAccessibilityService extends AccessibilityService {
    static volatile LumenAccessibilityService inst;

    @Override protected void onServiceConnected() { inst = this; }
    @Override public void onAccessibilityEvent(AccessibilityEvent e) {}
    @Override public void onInterrupt() {}
    @Override public boolean onUnbind(Intent i) { inst = null; return super.onUnbind(i); }

    String read() {
        StringBuilder sb = new StringBuilder();
        walk(getRootInActiveWindow(), sb, 0);
        return sb.toString();
    }

    private void walk(AccessibilityNodeInfo n, StringBuilder sb, int d) {
        if (n == null || d > 30) return;
        CharSequence t = n.getText(), c = n.getContentDescription();
        if (t != null || c != null) sb.append(t != null ? t : c).append('\n');
        for (int i = 0; i < n.getChildCount(); i++) walk(n.getChild(i), sb, d + 1);
    }

    boolean clickText(String s) {
        AccessibilityNodeInfo r = getRootInActiveWindow();
        if (r == null) return false;
        for (AccessibilityNodeInfo n : r.findAccessibilityNodeInfosByText(s)) {
            AccessibilityNodeInfo p = n;
            while (p != null && !p.isClickable()) p = p.getParent();
            if (p != null) return p.performAction(AccessibilityNodeInfo.ACTION_CLICK);
        }
        return false;
    }

    boolean type(String s) {
        AccessibilityNodeInfo f = findFocus(AccessibilityNodeInfo.FOCUS_INPUT);
        if (f == null) return false;
        Bundle b = new Bundle();
        b.putCharSequence(AccessibilityNodeInfo.ACTION_ARGUMENT_SET_TEXT_CHARSEQUENCE, s);
        return f.performAction(AccessibilityNodeInfo.ACTION_SET_TEXT, b);
    }

    boolean swipe(float x1, float y1, float x2, float y2, long ms) {
        Path p = new Path();
        p.moveTo(x1, y1);
        if (x1 != x2 || y1 != y2) p.lineTo(x2, y2);
        return dispatchGesture(new GestureDescription.Builder()
                .addStroke(new GestureDescription.StrokeDescription(p, 0, ms)).build(), null, null);
    }
}
EOF

cat > "$J/LumenBridge.java" <<'EOF'
package com.lumen.agent;

import android.accessibilityservice.AccessibilityService;
import android.app.admin.DevicePolicyManager;
import android.content.ComponentName;
import android.content.Context;
import android.content.Intent;
import android.provider.Settings;
import android.webkit.JavascriptInterface;

public class LumenBridge {
    private final Context c;

    LumenBridge(Context c) { this.c = c; }

    private LumenAccessibilityService s() { return LumenAccessibilityService.inst; }
    private ComponentName cn() { return new ComponentName(c, LumenAdminReceiver.class); }
    private DevicePolicyManager dpm() { return (DevicePolicyManager) c.getSystemService(Context.DEVICE_POLICY_SERVICE); }
    private void go(Intent i) { i.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK); c.startActivity(i); }
    private boolean g(int a) { return s() != null && s().performGlobalAction(a); }

    @JavascriptInterface public boolean accessibilityOn() { return s() != null; }
    @JavascriptInterface public void openAccessibilitySettings() { go(new Intent(Settings.ACTION_ACCESSIBILITY_SETTINGS)); }
    @JavascriptInterface public boolean adminOn() { return dpm().isAdminActive(cn()); }
    @JavascriptInterface public void requestAdmin() {
        go(new Intent(DevicePolicyManager.ACTION_ADD_DEVICE_ADMIN)
                .putExtra(DevicePolicyManager.EXTRA_DEVICE_ADMIN, cn())
                .putExtra(DevicePolicyManager.EXTRA_ADD_EXPLANATION, "Lumen AI device control"));
    }
    @JavascriptInterface public boolean lock() {
        if (!adminOn()) return false;
        dpm().lockNow();
        return true;
    }
    @JavascriptInterface public boolean openApp(String pkg) {
        Intent i = c.getPackageManager().getLaunchIntentForPackage(pkg);
        if (i == null) return false;
        go(i);
        return true;
    }
    @JavascriptInterface public String readScreen() { return s() == null ? "" : s().read(); }
    @JavascriptInterface public boolean clickText(String t) { return s() != null && s().clickText(t); }
    @JavascriptInterface public boolean typeText(String t) { return s() != null && s().type(t); }
    @JavascriptInterface public boolean tap(float x, float y) { return s() != null && s().swipe(x, y, x, y, 60); }
    @JavascriptInterface public boolean swipe(float x1, float y1, float x2, float y2) { return s() != null && s().swipe(x1, y1, x2, y2, 300); }
    @JavascriptInterface public boolean back() { return g(AccessibilityService.GLOBAL_ACTION_BACK); }
    @JavascriptInterface public boolean home() { return g(AccessibilityService.GLOBAL_ACTION_HOME); }
    @JavascriptInterface public boolean recents() { return g(AccessibilityService.GLOBAL_ACTION_RECENTS); }
}
EOF

cat > "$J/MainActivity.java" <<'EOF'
package com.lumen.agent;

import android.os.Bundle;
import com.getcapacitor.BridgeActivity;

public class MainActivity extends BridgeActivity {
    @Override public void onCreate(Bundle b) {
        super.onCreate(b);
        getBridge().getWebView().addJavascriptInterface(new LumenBridge(this), "LumenNative");
        getBridge().getWebView().reload();
    }
}
EOF

python3 - <<'PY'
p = 'android/app/src/main/AndroidManifest.xml'
s = open(p).read()
perms = '''<uses-permission android:name="android.permission.RECORD_AUDIO" />
    <uses-permission android:name="android.permission.MODIFY_AUDIO_SETTINGS" />
    <uses-permission android:name="android.permission.QUERY_ALL_PACKAGES" />
    <uses-permission android:name="android.permission.POST_NOTIFICATIONS" />
    '''
comps = '''<service android:name="com.lumen.agent.LumenAccessibilityService"
            android:permission="android.permission.BIND_ACCESSIBILITY_SERVICE" android:exported="false">
            <intent-filter><action android:name="android.accessibilityservice.AccessibilityService" /></intent-filter>
            <meta-data android:name="android.accessibilityservice" android:resource="@xml/accessibility_service_config" />
        </service>
        <receiver android:name="com.lumen.agent.LumenAdminReceiver"
            android:permission="android.permission.BIND_DEVICE_ADMIN" android:exported="true">
            <meta-data android:name="android.app.device_admin" android:resource="@xml/device_admin" />
            <intent-filter><action android:name="android.app.action.DEVICE_ADMIN_ENABLED" /></intent-filter>
        </receiver>
    '''
assert '<application' in s and '</application>' in s
s = s.replace('<application', perms + '<application', 1).replace('</application>', comps + '</application>', 1)
open(p, 'w').write(s)
PY
echo "Lumen project generated."
