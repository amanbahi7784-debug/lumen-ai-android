#!/usr/bin/env bash
# Generates the Lumen AI Android project: Capacitor shell + LumenDevice plugin
# (matches helpers/nativeBridge.tsx: window.Capacitor.Plugins.LumenDevice).
set -euo pipefail
PKG=app/lumen/ai
J=android/app/src/main/java/$PKG
R=android/app/src/main/res

cat > package.json <<'EOF'
{"name":"lumen-android","private":true,"dependencies":{"@capacitor/core":"^6.2.0","@capacitor/android":"^6.2.0","@capacitor/cli":"^6.2.0"}}
EOF

cat > capacitor.config.json <<'EOF'
{
  "appId": "app.lumen.ai",
  "appName": "Lumen AI",
  "webDir": "www",
  "server": { "url": "https://lumen-assistant.floot.app", "androidScheme": "https", "allowNavigation": ["lumen-assistant.floot.app", "*.floot.app"] },
  "android": { "allowMixedContent": false }
}
EOF

mkdir -p www
cat > www/index.html <<'EOF'
<!doctype html><html><head><meta charset="utf-8"><title>Lumen AI</title></head><body style="background:#02060f"></body></html>
EOF

npm install --no-audit --no-fund
npx cap add android

mkdir -p "$J" "$R/xml" "$R/values"

cat > "$R/values/lumen_strings.xml" <<'EOF'
<?xml version="1.0" encoding="utf-8"?>
<resources>
    <string name="lumen_admin_label">Lumen AI</string>
    <string name="lumen_admin_desc">Lets Lumen lock the screen, manage permissions and apply device policies when you ask.</string>
    <string name="lumen_accessibility_label">Lumen AI controls</string>
    <string name="lumen_accessibility_desc">Lets Lumen read what is on screen, tap, type, swipe and press Home/Back/Recents when you ask.</string>
    <string name="lumen_notifications_label">Lumen AI notifications</string>
</resources>
EOF

cat > "$R/xml/device_admin.xml" <<'EOF'
<?xml version="1.0" encoding="utf-8"?>
<device-admin xmlns:android="http://schemas.android.com/apk/res/android">
    <uses-policies>
        <force-lock />
        <limit-password />
        <watch-login />
        <reset-password />
        <wipe-data />
        <disable-camera />
        <disable-keyguard-features />
        <expire-password />
    </uses-policies>
</device-admin>
EOF

cat > "$R/xml/accessibility_service_config.xml" <<'EOF'
<?xml version="1.0" encoding="utf-8"?>
<accessibility-service xmlns:android="http://schemas.android.com/apk/res/android"
    android:accessibilityEventTypes="typeAllMask"
    android:accessibilityFeedbackType="feedbackGeneric"
    android:accessibilityFlags="flagDefault|flagRetrieveInteractiveWindows|flagIncludeNotImportantViews|flagRequestFilterKeyEvents"
    android:canRetrieveWindowContent="true"
    android:canPerformGestures="true"
    android:canTakeScreenshot="true"
    android:canRequestTouchExplorationMode="false"
    android:notificationTimeout="100"
    android:description="@string/lumen_accessibility_desc" />
EOF

cat > "$J/LumenAdminReceiver.java" <<'EOF'
package app.lumen.ai;

import android.app.admin.DeviceAdminReceiver;
import android.content.Context;
import android.content.Intent;

public class LumenAdminReceiver extends DeviceAdminReceiver {
    @Override
    public CharSequence onDisableRequested(Context context, Intent intent) {
        return "Lumen will lose screen-lock, permission and policy control.";
    }

    @Override
    public void onEnabled(Context context, Intent intent) {
        super.onEnabled(context, intent);
        LumenDevicePlugin.onAdminEnabled(context);
    }
}
EOF

cat > "$J/LumenAccessibilityService.java" <<'EOF'
package app.lumen.ai;

import android.accessibilityservice.AccessibilityService;
import android.accessibilityservice.GestureDescription;
import android.content.Context;
import android.content.Intent;
import android.graphics.Path;
import android.os.Bundle;
import android.provider.Settings;
import android.view.accessibility.AccessibilityEvent;
import android.view.accessibility.AccessibilityNodeInfo;

public class LumenAccessibilityService extends AccessibilityService {
    private static volatile LumenAccessibilityService instance;

    @Override protected void onServiceConnected() { instance = this; }
    @Override public boolean onUnbind(Intent intent) { instance = null; return super.onUnbind(intent); }
    @Override public void onAccessibilityEvent(AccessibilityEvent event) { }
    @Override public void onInterrupt() { }

    static boolean isEnabled(Context c) {
        String enabled = Settings.Secure.getString(c.getContentResolver(), Settings.Secure.ENABLED_ACCESSIBILITY_SERVICES);
        if (enabled == null) return false;
        String pkg = c.getPackageName();
        return enabled.contains(pkg + "/" + LumenAccessibilityService.class.getName());
    }

    static boolean global(int action) { return instance != null && instance.performGlobalAction(action); }

    static String readScreen() {
        if (instance == null) return "";
        StringBuilder sb = new StringBuilder();
        walk(instance.getRootInActiveWindow(), sb, 0);
        return sb.length() > 6000 ? sb.substring(0, 6000) : sb.toString();
    }

    private static void walk(AccessibilityNodeInfo n, StringBuilder sb, int depth) {
        if (n == null || depth > 40) return;
        CharSequence t = n.getText();
        CharSequence d = n.getContentDescription();
        if (t != null && t.length() > 0) sb.append(t).append('\n');
        else if (d != null && d.length() > 0) sb.append(d).append('\n');
        for (int i = 0; i < n.getChildCount(); i++) walk(n.getChild(i), sb, depth + 1);
    }

    static boolean clickText(String text) {
        if (instance == null || text == null) return false;
        AccessibilityNodeInfo root = instance.getRootInActiveWindow();
        if (root == null) return false;
        for (AccessibilityNodeInfo node : root.findAccessibilityNodeInfosByText(text)) {
            AccessibilityNodeInfo p = node;
            while (p != null && !p.isClickable()) p = p.getParent();
            if (p != null && p.performAction(AccessibilityNodeInfo.ACTION_CLICK)) return true;
        }
        return false;
    }

    static boolean typeText(String text) {
        if (instance == null) return false;
        AccessibilityNodeInfo f = instance.findFocus(AccessibilityNodeInfo.FOCUS_INPUT);
        if (f == null) return false;
        Bundle b = new Bundle();
        b.putCharSequence(AccessibilityNodeInfo.ACTION_ARGUMENT_SET_TEXT_CHARSEQUENCE, text);
        return f.performAction(AccessibilityNodeInfo.ACTION_SET_TEXT, b);
    }

    static boolean tap(float x, float y) { return swipe(x, y, x, y, 60); }

    static boolean swipe(float x1, float y1, float x2, float y2, long ms) {
        if (instance == null) return false;
        Path p = new Path();
        p.moveTo(x1, y1);
        if (x1 != x2 || y1 != y2) p.lineTo(x2, y2);
        GestureDescription.Builder gb = new GestureDescription.Builder();
        gb.addStroke(new GestureDescription.StrokeDescription(p, 0, Math.max(ms, 1)));
        return instance.dispatchGesture(gb.build(), null, null);
    }
}
EOF

cat > "$J/LumenNotificationListener.java" <<'EOF'
package app.lumen.ai;

import android.content.pm.PackageManager;
import android.service.notification.NotificationListenerService;
import android.service.notification.StatusBarNotification;

import java.util.LinkedHashSet;
import java.util.Set;

public class LumenNotificationListener extends NotificationListenerService {
    private static volatile LumenNotificationListener instance;

    @Override public void onListenerConnected() { instance = this; }
    @Override public void onListenerDisconnected() { instance = null; }

    static boolean isEnabled() { return instance != null; }

    static String summary() {
        if (instance == null) return "Notification access not granted";
        StatusBarNotification[] list;
        try { list = instance.getActiveNotifications(); } catch (Exception e) { return "Could not read notifications"; }
        if (list == null || list.length == 0) return "No active notifications";
        PackageManager pm = instance.getPackageManager();
        Set<String> apps = new LinkedHashSet<>();
        for (StatusBarNotification n : list) {
            try { apps.add(pm.getApplicationLabel(pm.getApplicationInfo(n.getPackageName(), 0)).toString()); }
            catch (PackageManager.NameNotFoundException e) { apps.add(n.getPackageName()); }
            if (apps.size() >= 6) break;
        }
        return list.length + " notification" + (list.length == 1 ? "" : "s") + ": " + String.join(", ", apps);
    }
}
EOFcat > "$J/LumenDevicePlugin.java" <<'EOF'
package app.lumen.ai;

import android.app.AlarmManager;
import android.app.NotificationManager;
import android.app.admin.DevicePolicyManager;
import android.content.ComponentName;
import android.content.Context;
import android.content.Intent;
import android.hardware.camera2.CameraAccessException;
import android.hardware.camera2.CameraManager;
import android.media.AudioManager;
import android.net.Uri;
import android.os.Build;
import android.provider.AlarmClock;
import android.provider.Settings;
import android.telephony.SmsManager;
import android.view.KeyEvent;

import com.getcapacitor.JSObject;
import com.getcapacitor.Plugin;
import com.getcapacitor.PluginCall;
import com.getcapacitor.PluginMethod;
import com.getcapacitor.annotation.CapacitorPlugin;
import com.getcapacitor.annotation.Permission;
import com.getcapacitor.annotation.PermissionCallback;

import java.io.BufferedReader;
import java.io.InputStreamReader;

/**
 * Bridges helpers/nativeBridge.tsx (website) to the Android device.
 * run({id, arg}) -> { ok, message }; permStatus/permRequest({id}) -> { state }.
 */
@CapacitorPlugin(
    name = "LumenDevice",
    permissions = {
        @Permission(strings = { "android.permission.CALL_PHONE" }, alias = "phone"),
        @Permission(strings = { "android.permission.SEND_SMS" }, alias = "sms"),
        @Permission(strings = { "android.permission.READ_CONTACTS" }, alias = "contacts"),
    }
)
public class LumenDevicePlugin extends Plugin {
    private static final int GLOBAL_BACK = 1, GLOBAL_HOME = 2, GLOBAL_RECENTS = 3, GLOBAL_LOCK = 8, GLOBAL_SCREENSHOT = 9;

    private DevicePolicyManager dpm() { return (DevicePolicyManager) getContext().getSystemService(Context.DEVICE_POLICY_SERVICE); }
    private ComponentName admin() { return new ComponentName(getContext(), LumenAdminReceiver.class); }
    private boolean adminActive() { return dpm().isAdminActive(admin()); }
    private boolean isOwner() { return dpm().isDeviceOwnerApp(getContext().getPackageName()); }

    static void onAdminEnabled(Context c) {
        // Hook for applying default policies once Device Admin / Device Owner is confirmed active. No policy is forced here.
    }

    private boolean hasRoot() {
        Process p = null;
        try {
            p = Runtime.getRuntime().exec(new String[]{"su", "-c", "id"});
            BufferedReader r = new BufferedReader(new InputStreamReader(p.getInputStream()));
            String line = r.readLine();
            return p.waitFor() == 0 && line != null && line.contains("uid=0");
        } catch (Exception e) {
            return false;
        } finally {
            if (p != null) p.destroy();
        }
    }

    private boolean runAsRoot(String cmd) {
        try {
            Process p = Runtime.getRuntime().exec(new String[]{"su", "-c", cmd});
            return p.waitFor() == 0;
        } catch (Exception e) {
            return false;
        }
    }

    private void ok(PluginCall call, String msg) { JSObject o = new JSObject(); o.put("ok", true); o.put("message", msg); call.resolve(o); }
    private void fail(PluginCall call, String msg) { JSObject o = new JSObject(); o.put("ok", false); o.put("message", msg); call.resolve(o); }
    private void needAccessibility(PluginCall call, boolean success) { if (success) ok(call, "Done"); else fail(call, "Turn on Accessibility first"); }
    private void openSettings(String action) { Intent i = new Intent(action); i.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK); getContext().startActivity(i); }

    @PluginMethod
    public void run(PluginCall call) {
        String id = call.getString("id", "");
        String arg = call.getString("arg", "");
        switch (id == null ? "" : id) {
            case "lock":
                if (adminActive()) { dpm().lockNow(); ok(call, "Screen locked"); }
                else needAccessibility(call, LumenAccessibilityService.global(GLOBAL_LOCK));
                return;
            case "call": {
                if (arg == null || arg.isEmpty()) { fail(call, "No number given"); return; }
                if (getContext().checkSelfPermission("android.permission.CALL_PHONE") != android.content.pm.PackageManager.PERMISSION_GRANTED) { fail(call, "Phone permission not granted"); return; }
                Intent i = new Intent(Intent.ACTION_CALL, Uri.parse("tel:" + Uri.encode(arg)));
                i.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK);
                getContext().startActivity(i);
                ok(call, "Calling " + arg);
                return;
            }
            case "sms": {
                int sep = arg == null ? -1 : arg.indexOf('|');
                if (sep < 0) { fail(call, "Expected number|message"); return; }
                if (getContext().checkSelfPermission("android.permission.SEND_SMS") != android.content.pm.PackageManager.PERMISSION_GRANTED) { fail(call, "SMS permission not granted"); return; }
                try {
                    SmsManager.getDefault().sendTextMessage(arg.substring(0, sep), null, arg.substring(sep + 1), null, null);
                    ok(call, "SMS sent");
                } catch (Exception e) { fail(call, "SMS failed: " + e.getMessage()); }
                return;
            }
            case "flashlight": {
                try {
                    CameraManager cm = (CameraManager) getContext().getSystemService(Context.CAMERA_SERVICE);
                    String camId = cm.getCameraIdList()[0];
                    cm.setTorchMode(camId, !"off".equals(arg));
                    ok(call, "off".equals(arg) ? "Flashlight off" : "Flashlight on");
                } catch (CameraAccessException e) { fail(call, "No flash available"); }
                return;
            }
            case "volume": {
                try {
                    AudioManager am = (AudioManager) getContext().getSystemService(Context.AUDIO_SERVICE);
                    int max = am.getStreamMaxVolume(AudioManager.STREAM_MUSIC);
                    int pct = Math.max(0, Math.min(100, Integer.parseInt(arg)));
                    am.setStreamVolume(AudioManager.STREAM_MUSIC, Math.round(max * pct / 100f), 0);
                    ok(call, "Volume set to " + pct + "%");
                } catch (Exception e) { fail(call, "Could not set volume"); }
                return;
            }
            case "brightness": {
                if (!Settings.System.canWrite(getContext())) { fail(call, "Grant Modify system settings first"); return; }
                try {
                    int pct = Math.max(1, Math.min(100, Integer.parseInt(arg)));
                    Settings.System.putInt(getContext().getContentResolver(), Settings.System.SCREEN_BRIGHTNESS, Math.round(pct * 255f / 100f));
                    ok(call, "Brightness set to " + pct + "%");
                } catch (Exception e) { fail(call, "Could not set brightness"); }
                return;
            }
            case "rotation":
                if (!Settings.System.canWrite(getContext())) { fail(call, "Grant Modify system settings first"); return; }
                Settings.System.putInt(getContext().getContentResolver(), Settings.System.ACCELEROMETER_ROTATION, "auto".equals(arg) ? 1 : 0);
                ok(call, "auto".equals(arg) ? "Auto-rotate on" : "Auto-rotate off");
                return;
            case "ringer":
                try {
                    AudioManager am = (AudioManager) getContext().getSystemService(Context.AUDIO_SERVICE);
                    int mode = "silent".equals(arg) ? AudioManager.RINGER_MODE_SILENT : "vibrate".equals(arg) ? AudioManager.RINGER_MODE_VIBRATE : AudioManager.RINGER_MODE_NORMAL;
                    am.setRingerMode(mode);
                    ok(call, "Ringer: " + arg);
                } catch (SecurityException e) { fail(call, "Grant Do Not Disturb access first"); }
                return;
            case "dnd": {
                NotificationManager nm = (NotificationManager) getContext().getSystemService(Context.NOTIFICATION_SERVICE);
                if (!nm.isNotificationPolicyAccessGranted()) { fail(call, "Grant Do Not Disturb access first"); return; }
                nm.setInterruptionFilter("on".equals(arg) ? NotificationManager.INTERRUPTION_FILTER_NONE : NotificationManager.INTERRUPTION_FILTER_ALL);
                ok(call, "on".equals(arg) ? "Do Not Disturb on" : "Do Not Disturb off");
                return;
            }
            case "media": {
                AudioManager am = (AudioManager) getContext().getSystemService(Context.AUDIO_SERVICE);
                int code = "next".equals(arg) ? KeyEvent.KEYCODE_MEDIA_NEXT : "prev".equals(arg) ? KeyEvent.KEYCODE_MEDIA_PREVIOUS : KeyEvent.KEYCODE_MEDIA_PLAY_PAUSE;
                am.dispatchMediaKeyEvent(new KeyEvent(KeyEvent.ACTION_DOWN, code));
                am.dispatchMediaKeyEvent(new KeyEvent(KeyEvent.ACTION_UP, code));
                ok(call, "Media: " + arg);
                return;
            }
            case "alarm": {
                Intent i = new Intent(AlarmClock.ACTION_SET_ALARM).putExtra(AlarmClock.EXTRA_MESSAGE, "Lumen").putExtra(AlarmClock.EXTRA_SKIP_UI, true);
                try {
                    String[] hm = arg.split(":");
                    i.putExtra(AlarmClock.EXTRA_HOUR, Integer.parseInt(hm[0])).putExtra(AlarmClock.EXTRA_MINUTES, Integer.parseInt(hm[1]));
                } catch (Exception e) { fail(call, "Expected HH:MM"); return; }
                i.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK);
                getContext().startActivity(i);
                ok(call, "Alarm set for " + arg);
                return;
            }
            case "openapp": {
                Intent li = getContext().getPackageManager().getLaunchIntentForPackage(arg);
                if (li == null) { fail(call, "App not found: " + arg); return; }
                li.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK);
                getContext().startActivity(li);
                ok(call, "Opened " + arg);
                return;
            }
            case "settings": openSettings(Settings.ACTION_SETTINGS); ok(call, "Opened Settings"); return;
            case "wifi": openSettings(Build.VERSION.SDK_INT >= 29 ? Settings.Panel.ACTION_WIFI : Settings.ACTION_WIFI_SETTINGS); ok(call, "Opened Wi-Fi"); return;
            case "bluetooth": openSettings(Settings.ACTION_BLUETOOTH_SETTINGS); ok(call, "Opened Bluetooth"); return;
            case "home": needAccessibility(call, LumenAccessibilityService.global(GLOBAL_HOME)); return;
            case "back": needAccessibility(call, LumenAccessibilityService.global(GLOBAL_BACK)); return;
            case "recents": needAccessibility(call, LumenAccessibilityService.global(GLOBAL_RECENTS)); return;
            case "screenshot": needAccessibility(call, LumenAccessibilityService.global(GLOBAL_SCREENSHOT)); return;
            case "notifications": ok(call, LumenNotificationListener.summary()); return;
            case "readscreen": ok(call, LumenAccessibilityService.readScreen()); return;
            case "clicktext": ok(call, LumenAccessibilityService.clickText(arg) ? "Tapped \"" + arg + "\"" : "Not found: " + arg); return;
            case "typetext": ok(call, LumenAccessibilityService.typeText(arg) ? "Typed" : "No focused field"); return;
            case "tap":
                try { String[] xy = arg.split(","); needAccessibility(call, LumenAccessibilityService.tap(Float.parseFloat(xy[0]), Float.parseFloat(xy[1]))); }
                catch (Exception e) { fail(call, "Expected x,y"); }
                return;
            case "swipe":
                try { String[] p = arg.split(","); needAccessibility(call, LumenAccessibilityService.swipe(Float.parseFloat(p[0]), Float.parseFloat(p[1]), Float.parseFloat(p[2]), Float.parseFloat(p[3]), 300)); }
                catch (Exception e) { fail(call, "Expected x1,y1,x2,y2"); }
                return;
            case "rootrun":
                if (!hasRoot()) { fail(call, "No root access on this device"); return; }
                ok(call, runAsRoot(arg) ? "Root command ran" : "Root command failed");
                return;
            default: fail(call, "Unknown action: " + id);
        }
    }

    @PluginMethod
    public void permStatus(PluginCall call) {
        JSObject o = new JSObject();
        o.put("state", stateOf(call.getString("id", "")));
        call.resolve(o);
    }

    @PluginMethod
    public void permRequest(PluginCall call) {
        String id = call.getString("id", "");
        switch (id == null ? "" : id) {
            case "deviceadmin": {
                Intent i = new Intent(DevicePolicyManager.ACTION_ADD_DEVICE_ADMIN)
                    .putExtra(DevicePolicyManager.EXTRA_DEVICE_ADMIN, admin())
                    .putExtra(DevicePolicyManager.EXTRA_ADD_EXPLANATION, "Lumen AI device control");
                i.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK);
                getContext().startActivity(i);
                break;
            }
            case "accessibility": openSettings(Settings.ACTION_ACCESSIBILITY_SETTINGS); break;
            case "overlay": openSettings(Settings.ACTION_MANAGE_OVERLAY_PERMISSION); break;
            case "notiflistener": openSettings(Settings.ACTION_NOTIFICATION_LISTENER_SETTINGS); break;
            case "usage": openSettings(Settings.ACTION_USAGE_ACCESS_SETTINGS); break;
            case "writesettings": openSettings(Settings.ACTION_MANAGE_WRITE_SETTINGS); break;
            case "dnd": openSettings(Settings.ACTION_NOTIFICATION_POLICY_ACCESS_SETTINGS); break;
            case "battery": openSettings(Settings.ACTION_REQUEST_IGNORE_BATTERY_OPTIMIZATIONS); break;
            case "exactalarm": if (Build.VERSION.SDK_INT >= 31) openSettings(Settings.ACTION_REQUEST_SCHEDULE_EXACT_ALARM); break;
            case "phone": requestPermissionForAlias("phone", call, "permCb"); return;
            case "sms": requestPermissionForAlias("sms", call, "permCb"); return;
            case "contacts": requestPermissionForAlias("contacts", call, "permCb"); return;
            default: break;
        }
        JSObject o = new JSObject();
        o.put("state", stateOf(id));
        call.resolve(o);
    }

    @PermissionCallback
    private void permCb(PluginCall call) {
        JSObject o = new JSObject();
        o.put("state", stateOf(call.getString("id", "")));
        call.resolve(o);
    }

    private String stateOf(String id) {
        Context c = getContext();
        switch (id == null ? "" : id) {
            case "deviceadmin": return adminActive() ? "granted" : "prompt";
            case "accessibility": return LumenAccessibilityService.isEnabled(c) ? "granted" : "prompt";
            case "overlay": return Settings.canDrawOverlays(c) ? "granted" : "prompt";
            case "notiflistener": return LumenNotificationListener.isEnabled() ? "granted" : "prompt";
            case "usage": {
                android.app.AppOpsManager ops = (android.app.AppOpsManager) c.getSystemService(Context.APP_OPS_SERVICE);
                int mode = ops.unsafeCheckOpNoThrow("android:get_usage_stats", android.os.Process.myUid(), c.getPackageName());
                return mode == android.app.AppOpsManager.MODE_ALLOWED ? "granted" : "prompt";
            }
            case "writesettings": return Settings.System.canWrite(c) ? "granted" : "prompt";
            case "dnd": {
                NotificationManager nm = (NotificationManager) c.getSystemService(Context.NOTIFICATION_SERVICE);
                return nm.isNotificationPolicyAccessGranted() ? "granted" : "prompt";
            }
            case "battery": {
                android.os.PowerManager pm = (android.os.PowerManager) c.getSystemService(Context.POWER_SERVICE);
                return pm.isIgnoringBatteryOptimizations(c.getPackageName()) ? "granted" : "prompt";
            }
            case "exactalarm": {
                if (Build.VERSION.SDK_INT < 31) return "granted";
                AlarmManager am = (AlarmManager) c.getSystemService(Context.ALARM_SERVICE);
                return am.canScheduleExactAlarms() ? "granted" : "prompt";
            }
            case "phone": return c.checkSelfPermission("android.permission.CALL_PHONE") == android.content.pm.PackageManager.PERMISSION_GRANTED ? "granted" : "prompt";
            case "sms": return c.checkSelfPermission("android.permission.SEND_SMS") == android.content.pm.PackageManager.PERMISSION_GRANTED ? "granted" : "prompt";
            case "contacts": return c.checkSelfPermission("android.permission.READ_CONTACTS") == android.content.pm.PackageManager.PERMISSION_GRANTED ? "granted" : "prompt";
            default: return "unsupported";
        }
    }

    @PluginMethod
    public void status(PluginCall call) {
        JSObject o = new JSObject();
        o.put("deviceAdmin", adminActive());
        o.put("deviceOwner", isOwner());
        o.put("accessibility", LumenAccessibilityService.isEnabled(getContext()));
        o.put("notifications", LumenNotificationListener.isEnabled());
        o.put("root", hasRoot());
        call.resolve(o);
    }cat > "$J/MainActivity.java" <<'EOF'
package app.lumen.ai;

import android.os.Bundle;
import com.getcapacitor.BridgeActivity;

public class MainActivity extends BridgeActivity {
    @Override
    public void onCreate(Bundle savedInstanceState) {
        registerPlugin(LumenDevicePlugin.class);
        super.onCreate(savedInstanceState);
    }
}
EOF

python3 - <<'PY'
p = 'android/app/src/main/AndroidManifest.xml'
s = open(p).read()

if 'xmlns:tools=' not in s:
    s = s.replace('<manifest ', '<manifest xmlns:tools="http://schemas.android.com/tools" ', 1)

perms = '''<uses-permission android:name="android.permission.CALL_PHONE" />
    <uses-permission android:name="android.permission.SEND_SMS" />
    <uses-permission android:name="android.permission.READ_CONTACTS" />
    <uses-permission android:name="android.permission.SET_ALARM" />
    <uses-permission android:name="android.permission.WRITE_SETTINGS" tools:ignore="ProtectedPermissions" />
    <uses-permission android:name="android.permission.ACCESS_NOTIFICATION_POLICY" />
    <uses-permission android:name="android.permission.REQUEST_IGNORE_BATTERY_OPTIMIZATIONS" />
    <uses-permission android:name="android.permission.SCHEDULE_EXACT_ALARM" />
    <uses-permission android:name="android.permission.SYSTEM_ALERT_WINDOW" />
    <uses-permission android:name="android.permission.PACKAGE_USAGE_STATS" tools:ignore="ProtectedPermissions" />
    <uses-permission android:name="android.permission.CAMERA" />
    <uses-permission android:name="android.permission.RECORD_AUDIO" />
    <uses-permission android:name="android.permission.MODIFY_AUDIO_SETTINGS" />
    <uses-permission android:name="android.permission.ACCESS_FINE_LOCATION" />
    <uses-permission android:name="android.permission.POST_NOTIFICATIONS" />
    <uses-permission android:name="android.permission.FOREGROUND_SERVICE" />
    <queries>
        <intent>
            <action android:name="android.intent.action.MAIN" />
            <category android:name="android.intent.category.LAUNCHER" />
        </intent>
    </queries>
    '''

comps = '''<receiver android:name=".LumenAdminReceiver" android:exported="true" android:label="@string/lumen_admin_label"
        android:description="@string/lumen_admin_desc" android:permission="android.permission.BIND_DEVICE_ADMIN">
        <meta-data android:name="android.app.device_admin" android:resource="@xml/device_admin" />
        <intent-filter><action android:name="android.app.action.DEVICE_ADMIN_ENABLED" /></intent-filter>
    </receiver>
    <service android:name=".LumenAccessibilityService" android:exported="true" android:label="@string/lumen_accessibility_label"
        android:permission="android.permission.BIND_ACCESSIBILITY_SERVICE">
        <intent-filter><action android:name="android.accessibilityservice.AccessibilityService" /></intent-filter>
        <meta-data android:name="android.accessibilityservice" android:resource="@xml/accessibility_service_config" />
    </service>
    <service android:name=".LumenNotificationListener" android:exported="true" android:label="@string/lumen_notifications_label"
        android:permission="android.permission.BIND_NOTIFICATION_LISTENER_SERVICE">
        <intent-filter><action android:name="android.service.notification.NotificationListenerService" /></intent-filter>
    </service>
    '''

assert '<application' in s and '</application>' in s
s = s.replace('<application', perms + '<application', 1)
s = s.replace('</application>', comps + '</application>', 1)
open(p, 'w').write(s)
PY

if [ -f android/variables.gradle ]; then
  sed -i 's/minSdkVersion = [0-9]*/minSdkVersion = 26/' android/variables.gradle
fi

echo "Lumen Android project generated (app.lumen.ai, LumenDevice plugin)."
}
EOF
