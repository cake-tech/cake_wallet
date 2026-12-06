package com.cakewallet.cake_wallet;

import androidx.annotation.NonNull;
import androidx.annotation.Nullable;

import io.flutter.embedding.android.FlutterFragmentActivity;
import io.flutter.embedding.engine.FlutterEngine;
import io.flutter.plugins.GeneratedPluginRegistrant;

import io.flutter.plugin.common.EventChannel;
import io.flutter.plugin.common.MethodCall;
import io.flutter.plugin.common.MethodChannel;

import android.os.Handler;
import android.os.Looper;
import android.view.WindowManager;
import android.content.ComponentName;
import android.content.Intent;
import android.content.pm.ActivityInfo;
import android.content.pm.PackageManager;
import android.net.Uri;
import android.os.PowerManager;
import android.provider.Settings;

import java.security.SecureRandom;
import java.util.ArrayList;
import java.util.List;

public class WalletActivity extends FlutterFragmentActivity {
    final String UTILS_CHANNEL = "com.cake_wallet/native_utils";
    final String PHONE_CALL_STATUS_CHANNEL = "com.cake_wallet/phone_call_status";
    final String APP_ICON_ALIAS_PREFIX = MainActivity.class.getPackage().getName() + ".AppIcon";
    boolean isAppSecure = false;

    @Override
    public void configureFlutterEngine(@NonNull FlutterEngine flutterEngine) {
        GeneratedPluginRegistrant.registerWith(flutterEngine);

        MethodChannel utilsChannel =
                new MethodChannel(flutterEngine.getDartExecutor().getBinaryMessenger(),
                        UTILS_CHANNEL);

        utilsChannel.setMethodCallHandler(this::handle);

        new EventChannel(flutterEngine.getDartExecutor().getBinaryMessenger(),
                PHONE_CALL_STATUS_CHANNEL).setStreamHandler(new PhoneCallStatusStreamHandler(this));
    }

    private void handle(@NonNull MethodCall call, @NonNull MethodChannel.Result result) {
        Handler handler = new Handler(Looper.getMainLooper());

        try {
            switch (call.method) {
                case "sec_random":
                    int count = call.argument("count");
                    SecureRandom random = new SecureRandom();
                    byte bytes[] = new byte[count];
                    random.nextBytes(bytes);
                    handler.post(() -> result.success(bytes));
                    break;
                case "setIsAppSecure":
                    isAppSecure = call.argument("isAppSecure");
                    if (isAppSecure) {
                        getWindow().setFlags(WindowManager.LayoutParams.FLAG_SECURE, WindowManager.LayoutParams.FLAG_SECURE);
                    } else {
                        getWindow().clearFlags(WindowManager.LayoutParams.FLAG_SECURE);
                    }
                    break;
                case "disableBatteryOptimization":
                    disableBatteryOptimization();
                    handler.post(() -> result.success(null));
                    break;
                case "isBatteryOptimizationDisabled":
                    boolean isDisabled = isBatteryOptimizationDisabled();
                    handler.post(() -> result.success(isDisabled));
                    break;
                case "is_on_phone_call":
                    boolean isOnPhoneCall = PhoneCallStatusStreamHandler.isOnPhoneCall(this);
                    handler.post(() -> result.success(isOnPhoneCall));
                    break;
                case "get_app_icon":
                    String appIcon = getAppIcon();
                    handler.post(() -> result.success(appIcon));
                    break;
                case "set_app_icon":
                    setAppIcon(call.argument("name"));
                    handler.post(() -> result.success(null));
                    break;
                default:
                    handler.post(() -> result.notImplemented());
            }
        } catch (Exception e) {
            handler.post(() -> result.error("UNCAUGHT_ERROR", e.getMessage(), null));
        }
    }

    private void disableBatteryOptimization() {
        String packageName = getPackageName();
        PowerManager pm = (PowerManager) getSystemService(POWER_SERVICE);
        if (!pm.isIgnoringBatteryOptimizations(packageName)) {
            Intent intent = new Intent();
            intent.setAction(Settings.ACTION_REQUEST_IGNORE_BATTERY_OPTIMIZATIONS);
            intent.setData(Uri.parse("package:" + packageName));
            startActivity(intent);
        }
    }

    private boolean isBatteryOptimizationDisabled() {
        String packageName = getPackageName();
        PowerManager pm = (PowerManager) getSystemService(POWER_SERVICE);
        return pm.isIgnoringBatteryOptimizations(packageName);
    }

    private List<ActivityInfo> appIconComponents() throws PackageManager.NameNotFoundException {
        ActivityInfo[] activities = getPackageManager().getPackageInfo(getPackageName(),
                PackageManager.GET_ACTIVITIES | PackageManager.MATCH_DISABLED_COMPONENTS).activities;
        List<ActivityInfo> components = new ArrayList<>();
        for (ActivityInfo info : activities) {
            if (info.name.equals(MainActivity.class.getName()) || info.name.startsWith(APP_ICON_ALIAS_PREFIX)) {
                components.add(info);
            }
        }
        return components;
    }

    @Nullable
    private ActivityInfo findComponent(List<ActivityInfo> components, String className) {
        for (ActivityInfo info : components) {
            if (info.name.equals(className)) {
                return info;
            }
        }
        return null;
    }

    private boolean isEnabled(ActivityInfo info) {
        int state = getPackageManager().getComponentEnabledSetting(new ComponentName(this, info.name));
        return state == PackageManager.COMPONENT_ENABLED_STATE_DEFAULT
                ? info.enabled
                : state == PackageManager.COMPONENT_ENABLED_STATE_ENABLED;
    }

    // Aliases go back to their manifest default: explicitly disabling the entry the app was started through closes it
    private void setEnabled(ActivityInfo info, boolean enabled) {
        int state = enabled == info.enabled
                ? PackageManager.COMPONENT_ENABLED_STATE_DEFAULT
                : enabled ? PackageManager.COMPONENT_ENABLED_STATE_ENABLED : PackageManager.COMPONENT_ENABLED_STATE_DISABLED;
        getPackageManager().setComponentEnabledSetting(
                new ComponentName(this, info.name), state, PackageManager.DONT_KILL_APP);
    }

    @Nullable
    private String getAppIcon() throws PackageManager.NameNotFoundException {
        for (ActivityInfo info : appIconComponents()) {
            if (isEnabled(info)) {
                boolean isDefault = info.name.equals(MainActivity.class.getName());
                return isDefault ? null : info.name.substring(info.name.lastIndexOf('.') + 1);
            }
        }
        return null;
    }

    private void setAppIcon(@Nullable String name) throws PackageManager.NameNotFoundException {
        List<ActivityInfo> components = appIconComponents();
        ActivityInfo target = findComponent(components, name != null
                ? MainActivity.class.getPackage().getName() + "." + name
                : MainActivity.class.getName());
        if (target == null) {
            throw new IllegalArgumentException("Unknown app icon: " + name);
        }

        // Enable first, the launcher must never see the app without an entry
        setEnabled(target, true);
        for (ActivityInfo info : components) {
            if (info != target) {
                setEnabled(info, false);
            }
        }
    }

}
