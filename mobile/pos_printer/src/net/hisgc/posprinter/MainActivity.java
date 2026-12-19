package net.hisgc.posprinter;

import android.app.Activity;
import android.content.Intent;
import android.graphics.Typeface;
import android.os.Bundle;
import android.os.Handler;
import android.os.Looper;
import android.util.Log;
import android.view.Gravity;
import android.view.ViewGroup;
import android.widget.Button;
import android.widget.LinearLayout;
import android.widget.ScrollView;
import android.widget.TextView;

/**
 * Simple status / test screen for the POS printer bridge.
 */
public class MainActivity extends Activity {

    private static final String TAG = "PosPrinter";

    private TextView statusView;
    private Button testButton;
    private final Handler mainHandler = new Handler(Looper.getMainLooper());

    @Override
    protected void onCreate(Bundle savedInstanceState) {
        super.onCreate(savedInstanceState);
        Log.i(TAG, "MainActivity opened");

        int padding = (int) (20 * getResources().getDisplayMetrics().density);

        LinearLayout layout = new LinearLayout(this);
        layout.setOrientation(LinearLayout.VERTICAL);
        layout.setPadding(padding, padding, padding, padding);

        TextView title = new TextView(this);
        title.setText("POS Thermal Printer");
        title.setTextSize(22);
        title.setTypeface(Typeface.DEFAULT_BOLD);
        layout.addView(title);

        statusView = new TextView(this);
        statusView.setTextSize(16);
        statusView.setPadding(0, padding / 2, 0, padding / 2);
        statusView.setText("Checking built-in printer…");
        layout.addView(statusView);

        TextView help = new TextView(this);
        help.setText("Once installed, this printer is available in Android/Chrome's print dialog as \"POS Thermal Printer\".\n\n"
                + "In Chrome: tap Print → choose POS Thermal Printer → Print.");
        help.setTextSize(14);
        help.setPadding(0, padding / 2, 0, padding);
        layout.addView(help);

        testButton = new Button(this);
        testButton.setText("Test print");
        testButton.setEnabled(false);
        testButton.setOnClickListener(v -> runTestPrint());
        layout.addView(testButton);

        Button settingsButton = new Button(this);
        settingsButton.setText("Open Android print settings");
        settingsButton.setOnClickListener(v -> {
            try {
                startActivity(new Intent("android.settings.ACTION_PRINT_SETTINGS"));
            } catch (Exception e) {
                Log.w(TAG, "Cannot open print settings", e);
            }
        });
        layout.addView(settingsButton);

        ScrollView scrollView = new ScrollView(this);
        scrollView.addView(layout);
        setContentView(scrollView);

        boolean autoTest = getIntent() != null && getIntent().getBooleanExtra("auto_test", false);
        refreshStatus(autoTest);
    }

    private void refreshStatus(final boolean autoTest) {
        new Thread(() -> {
            IposPrinterClient client = new IposPrinterClient(this);
            String text;
            boolean ready = false;
            try {
                client.connect();
                int status = client.getStatus();
                ready = status == 0;
                text = "iPOS printer service: connected\nStatus: " + IposPrinterClient.statusText(status) + " (" + status + ")";
                Log.i(TAG, "Status=" + status);
            } catch (Exception e) {
                text = "iPOS printer service: " + e.getMessage();
                Log.e(TAG, "Status check failed", e);
            } finally {
                client.disconnect();
            }
            final String finalText = text;
            final boolean finalReady = ready;
            mainHandler.post(() -> {
                statusView.setText(finalText);
                testButton.setEnabled(finalReady);
                if (autoTest && finalReady) {
                    runTestPrint();
                }
            });
        }, "pos-printer-status").start();
    }

    private void runTestPrint() {
        testButton.setEnabled(false);
        statusView.setText("Printing test page…");
        new Thread(() -> {
            IposPrinterClient client = new IposPrinterClient(this);
            String message;
            try {
                client.connect();
                client.printTestPage();
                message = "Test print sent to the printer.";
                Log.i(TAG, "Test print sent");
            } catch (Exception e) {
                message = "Test print failed: " + e.getMessage();
                Log.e(TAG, "Test print failed", e);
            } finally {
                client.disconnect();
            }
            final String finalMessage = message;
            mainHandler.post(() -> {
                statusView.setText(finalMessage);
                testButton.setEnabled(true);
            });
        }, "pos-printer-test").start();
    }

    @Override
    protected void onSaveInstanceState(Bundle outState) {
        super.onSaveInstanceState(outState);
    }
}
