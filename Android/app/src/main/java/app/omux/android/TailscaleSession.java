package app.omux.android;

import android.app.Activity;
import android.app.Application;
import android.content.Context;
import android.content.Intent;
import android.net.ConnectivityManager;
import android.net.NetworkCapabilities;
import android.provider.Settings;
import android.os.Bundle;
import android.os.Handler;
import android.os.Looper;

/** Optional control of the installed Tailscale app through its automation actions. */
public final class TailscaleSession implements Application.ActivityLifecycleCallbacks {
    private static final String PACKAGE = "com.tailscale.ipn";
    private static final String PREF = "follow-omnix";
    private static TailscaleSession instance;
    private final Context context;
    private boolean requestedConnection;
    private final Handler handler = new Handler(Looper.getMainLooper());
    private final Runnable stopWhenBackgrounded = this::disconnect;
    private int startedActivities;

    private TailscaleSession(Context context) {
        this.context = context;
    }

    public static void install(Activity activity) {
        if (instance != null) return;
        instance = new TailscaleSession(activity.getApplicationContext());
        activity.getApplication().registerActivityLifecycleCallbacks(instance);
    }

    static boolean enabled(Context context) {
        return context.getSharedPreferences("tailscale", Context.MODE_PRIVATE).getBoolean(PREF, false);
    }

    static void setEnabled(Activity activity, boolean enabled) {
        install(activity);
        activity.getSharedPreferences("tailscale", Context.MODE_PRIVATE).edit().putBoolean(PREF, enabled).apply();
        if (enabled) instance.connect();
        else instance.disconnect();
    }

    @Override public void onActivityStarted(Activity activity) {
        if (startedActivities++ == 0) {
            handler.removeCallbacks(stopWhenBackgrounded);
            if (enabled(context)) connect();
        }
    }

    @Override public void onActivityStopped(Activity activity) {
        if (startedActivities > 0 && --startedActivities == 0) {
            // Switching screens and configuration changes briefly stop the previous activity.
            handler.postDelayed(stopWhenBackgrounded, 750);
        }
    }

    @Override public void onActivityCreated(Activity activity, Bundle state) {}
    @Override public void onActivityResumed(Activity activity) {}
    @Override public void onActivityPaused(Activity activity) {}
    @Override public void onActivitySaveInstanceState(Activity activity, Bundle state) {}
    @Override public void onActivityDestroyed(Activity activity) {}

    private void connect() {
        if (requestedConnection || alwaysOn() || hasActiveVPN()) return;
        requestedConnection = send("CONNECT_VPN");
    }

    private void disconnect() {
        if (!requestedConnection) return;
        requestedConnection = false;
        if (!alwaysOn()) send("DISCONNECT_VPN");
    }

    private boolean send(String action) {
        Intent command = new Intent(PACKAGE + "." + action).setPackage(PACKAGE);
        if (context.getPackageManager().queryBroadcastReceivers(command, 0).isEmpty()) return false;
        context.sendBroadcast(command);
        return true;
    }

    private boolean alwaysOn() {
        String configured = Settings.Secure.getString(context.getContentResolver(), "always_on_vpn_app");
        return configured != null && !configured.isEmpty();
    }

    private boolean hasActiveVPN() {
        ConnectivityManager manager = context.getSystemService(ConnectivityManager.class);
        if (manager == null) return true;
        NetworkCapabilities active = manager.getNetworkCapabilities(manager.getActiveNetwork());
        if (active != null && active.hasTransport(NetworkCapabilities.TRANSPORT_VPN)) return true;
        // A per-app VPN can be active even when it excludes Omnix.
        try {
            var interfaces = java.net.NetworkInterface.getNetworkInterfaces();
            while (interfaces != null && interfaces.hasMoreElements()) {
                var network = interfaces.nextElement();
                if (network.isUp() && (network.getName().startsWith("tun") || network.getName().startsWith("wg"))) {
                    return true;
                }
            }
        } catch (java.net.SocketException ignored) {
            return true;
        }
        return false;
    }
}
