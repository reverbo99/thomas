package net.hisgc.posprinter;

import android.content.ComponentName;
import android.content.Context;
import android.content.Intent;
import android.content.ServiceConnection;
import android.graphics.Bitmap;
import android.os.IBinder;
import android.os.RemoteException;

import com.iposprinter.iposprinterservice.IPosPrinterCallback;
import com.iposprinter.iposprinterservice.IPosPrinterService;

import java.io.IOException;
import java.util.Locale;
import java.util.concurrent.CountDownLatch;
import java.util.concurrent.TimeUnit;

/**
 * Minimal client for the device's built-in iPOS thermal printer service
 * (com.iposprinter.iposprinterservice, as used by the Hardware Manager
 * "Printer Test" screen).
 */
final class IposPrinterClient {

    static final String SERVICE_PACKAGE = "com.iposprinter.iposprinterservice";
    static final String SERVICE_ACTION = "com.iposprinter.iposprinterservice.IPosPrintService";

    /** Printable width of the 58mm head: 384 dots (bitmapSize 16 * 24). */
    static final int PRINTER_WIDTH_DOTS = 384;
    static final int BITMAP_SIZE_UNITS = 16;

    private final Context context;
    private IPosPrinterService service;
    private ServiceConnection connection;

    IposPrinterClient(Context context) {
        this.context = context.getApplicationContext();
    }

    void connect() throws IOException {
        if (service != null) {
            return;
        }
        final CountDownLatch latch = new CountDownLatch(1);
        connection = new ServiceConnection() {
            @Override
            public void onServiceConnected(ComponentName name, IBinder binder) {
                service = IPosPrinterService.Stub.asInterface(binder);
                latch.countDown();
            }

            @Override
            public void onServiceDisconnected(ComponentName name) {
                service = null;
            }
        };

        Intent intent = new Intent(SERVICE_ACTION);
        intent.setPackage(SERVICE_PACKAGE);
        boolean bound;
        try {
            bound = context.bindService(intent, connection, Context.BIND_AUTO_CREATE);
        } catch (SecurityException e) {
            connection = null;
            throw new IOException("Cannot bind to iPOS printer service: " + e.getMessage(), e);
        }
        if (!bound) {
            connection = null;
            throw new IOException("iPOS printer service is not installed on this device");
        }
        try {
            if (!latch.await(5, TimeUnit.SECONDS)) {
                disconnect();
                throw new IOException("Timed out connecting to iPOS printer service");
            }
        } catch (InterruptedException e) {
            Thread.currentThread().interrupt();
            disconnect();
            throw new IOException("Interrupted connecting to iPOS printer service", e);
        }
        if (service == null) {
            disconnect();
            throw new IOException("iPOS printer service returned no binder");
        }
    }

    void disconnect() {
        if (connection != null) {
            try {
                context.unbindService(connection);
            } catch (IllegalArgumentException ignored) {
                // Already unbound.
            }
            connection = null;
        }
        service = null;
    }

    int getStatus() throws RemoteException, IOException {
        requireService();
        return service.getPrinterStatus();
    }

    static String statusText(int status) {
        switch (status) {
            case 0:
                return "Ready";
            case 1:
                return "Out of paper";
            case 2:
                return "Print head is too hot";
            case 3:
                return "Printer motor is too hot";
            case 4:
                return "Paper cover is open";
            case 10:
                return "Low battery";
            default:
                return "Printer not ready (status " + status + ")";
        }
    }

    /**
     * Sends a monochrome bitmap (width {@link #PRINTER_WIDTH_DOTS}) to the printer.
     * The bitmap is sliced into small Binder-safe chunks.
     */
    void printMonoBitmap(Bitmap mono) throws RemoteException, IOException {
        requireService();
        if (mono == null || mono.getHeight() <= 0) {
            return;
        }
        int width = mono.getWidth();
        if (width != PRINTER_WIDTH_DOTS) {
            throw new IOException("Unexpected bitmap width " + width + " (expected " + PRINTER_WIDTH_DOTS + ")");
        }

        final int chunkRows = 180;
        for (int y = 0; y < mono.getHeight(); y += chunkRows) {
            int rows = Math.min(chunkRows, mono.getHeight() - y);
            Bitmap chunk = Bitmap.createBitmap(mono, 0, y, width, rows);
            try {
                ResultCallback cb = new ResultCallback();
                service.printBitmap(0, BITMAP_SIZE_UNITS, chunk, cb);
                checkCallback(cb);
            } finally {
                chunk.recycle();
            }
        }
    }

    void finish(int feedRows) throws RemoteException, IOException {
        requireService();
        ResultCallback cb = new ResultCallback();
        service.printerPerformPrint(feedRows, cb);
        checkCallback(cb);
    }

    /** Sends a one-page test print using the same bitmap path as PDF jobs. */
    void printTestPage() throws RemoteException, IOException {
        requireService();
        int status = service.getPrinterStatus();
        if (status != 0) {
            throw new IOException(statusText(status));
        }
        Bitmap mono = ThermalRenderer.renderTestCard();
        try {
            printMonoBitmap(mono);
            finish(50);
        } finally {
            mono.recycle();
        }
    }

    private void requireService() throws IOException {
        if (service == null) {
            throw new IOException("Printer service is not connected");
        }
    }

    private static void checkCallback(ResultCallback cb) throws IOException {
        String result = cb.result;
        if (result == null) {
            return;
        }
        String lower = result.toLowerCase(Locale.US);
        // iPOS returns "NO ERROR" / "NO ERROR !" on success.
        String check = lower.replace("no error", "");
        if (check.contains("paper") || check.contains("error") || check.contains("null")
                || check.contains("range") || check.contains("destroy") || check.contains("cover")) {
            throw new IOException("Printer error: " + result);
        }
    }

    private static final class ResultCallback extends IPosPrinterCallback.Stub {
        volatile String result;
        volatile boolean runResult = true;

        @Override
        public void onRunResult(boolean isSuccess) {
            runResult = isSuccess;
        }

        @Override
        public void onReturnString(String value) {
            result = value;
        }
    }
}
