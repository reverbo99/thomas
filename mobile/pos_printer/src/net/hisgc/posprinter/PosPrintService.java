package net.hisgc.posprinter;

import android.graphics.Bitmap;
import android.graphics.Color;
import android.graphics.pdf.PdfRenderer;
import android.os.Handler;
import android.os.Looper;
import android.os.ParcelFileDescriptor;
import android.printservice.PrintDocument;
import android.printservice.PrintJob;
import android.printservice.PrintService;
import android.printservice.PrinterDiscoverySession;
import android.util.Log;

import java.io.File;
import java.io.FileInputStream;
import java.io.FileOutputStream;
import java.io.IOException;
import java.util.concurrent.Callable;
import java.util.concurrent.ExecutionException;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;
import java.util.concurrent.FutureTask;

/**
 * Android PrintService that receives print jobs (PDF) from Chrome/system and
 * sends every page to the built-in iPOS 58mm thermal printer.
 */
public final class PosPrintService extends PrintService {

    private static final String TAG = "PosPrinter";
    private static final int FEED_ROWS_AFTER_JOB = 60;

    private ExecutorService executor;
    private final Handler mainHandler = new Handler(Looper.getMainLooper());

    @Override
    public void onCreate() {
        super.onCreate();
        executor = Executors.newSingleThreadExecutor();
        Log.i(TAG, "PosPrintService created");
    }

    @Override
    public void onDestroy() {
        if (executor != null) {
            executor.shutdownNow();
        }
        super.onDestroy();
    }

    @Override
    protected PrinterDiscoverySession onCreatePrinterDiscoverySession() {
        Log.i(TAG, "Creating printer discovery session");
        return new PosPrinterDiscoverySession(this);
    }

    @Override
    protected void onRequestCancelPrintJob(PrintJob printJob) {
        Log.i(TAG, "Cancelling print job " + printJob.getId());
        printJob.cancel();
    }

    @Override
    protected void onPrintJobQueued(final PrintJob printJob) {
        Log.i(TAG, "Print job queued " + printJob.getId());
        // PrintJob.start() and the other PrintJob callbacks must run on the main thread.
        if (!printJob.start()) {
            Log.w(TAG, "Print job could not be started");
            return;
        }
        executor.execute(new Runnable() {
            @Override
            public void run() {
                handlePrintJob(printJob);
            }
        });
    }

    private void handlePrintJob(final PrintJob printJob) {
        IposPrinterClient client = new IposPrinterClient(this);
        ParcelFileDescriptor sourcePfd = null;
        ParcelFileDescriptor pdfPfd = null;
        File tempFile = null;
        try {
            mainHandler.post(new Runnable() {
                @Override
                public void run() {
                    printJob.setStatus("Connecting to POS printer…");
                }
            });
            client.connect();

            int status = client.getStatus();
            if (status != 0) {
                throw new IOException(IposPrinterClient.statusText(status));
            }

            sourcePfd = callOnMain(new Callable<ParcelFileDescriptor>() {
                @Override
                public ParcelFileDescriptor call() {
                    PrintDocument document = printJob.getDocument();
                    return document != null ? document.getData() : null;
                }
            });
            if (sourcePfd == null) {
                throw new IOException("Print document has no data");
            }

            // The spooler supplies a non-seekable pipe, but PdfRenderer needs a
            // seekable descriptor, so copy the PDF into a temporary file first.
            tempFile = File.createTempFile("posprint-", ".pdf", getCacheDir());
            try (FileInputStream in = new ParcelFileDescriptor.AutoCloseInputStream(sourcePfd);
                 FileOutputStream out = new FileOutputStream(tempFile)) {
                sourcePfd = null; // now owned and closed by AutoCloseInputStream
                byte[] buffer = new byte[16 * 1024];
                int read;
                while ((read = in.read(buffer)) > 0) {
                    out.write(buffer, 0, read);
                }
            }

            pdfPfd = ParcelFileDescriptor.open(tempFile, ParcelFileDescriptor.MODE_READ_ONLY);
            ParcelFileDescriptor rendererPfd = pdfPfd;
            pdfPfd = null; // PdfRenderer takes ownership and closes it

            mainHandler.post(new Runnable() {
                @Override
                public void run() {
                    printJob.setStatus("Printing…");
                }
            });
            int pageCount;
            try (PdfRenderer renderer = new PdfRenderer(rendererPfd)) {
                pageCount = renderer.getPageCount();
                Log.i(TAG, "Rendering " + pageCount + " PDF page(s)");
                for (int index = 0; index < pageCount; index++) {
                    if (isCancelledOnMain(printJob)) {
                        Log.i(TAG, "Print job cancelled before page " + (index + 1));
                        return;
                    }
                    try (PdfRenderer.Page page = renderer.openPage(index)) {
                        Bitmap mono = renderPageMono(page);
                        if (mono == null) {
                            Log.i(TAG, "Page " + (index + 1) + " is blank, skipped");
                            continue;
                        }
                        try {
                            client.printMonoBitmap(mono);
                        } finally {
                            mono.recycle();
                        }
                    }
                    final float progress = (index + 1) / (float) Math.max(1, pageCount);
                    mainHandler.post(new Runnable() {
                        @Override
                        public void run() {
                            printJob.setProgress(progress);
                        }
                    });
                }
            }

            if (isCancelledOnMain(printJob)) {
                return;
            }
            client.finish(FEED_ROWS_AFTER_JOB);
            mainHandler.post(new Runnable() {
                @Override
                public void run() {
                    printJob.complete();
                    Log.i(TAG, "Print job completed");
                }
            });
        } catch (Throwable error) {
            boolean cancelled = false;
            try {
                cancelled = isCancelledOnMain(printJob);
            } catch (Exception ignored) {
                // If cancellation state cannot be read, report the failure.
            }
            if (cancelled) {
                Log.i(TAG, "Print job cancelled");
                return;
            }
            Log.e(TAG, "Print job failed", error);
            final String message = error.getMessage() != null
                    ? error.getMessage() : error.getClass().getSimpleName();
            mainHandler.post(new Runnable() {
                @Override
                public void run() {
                    printJob.fail(message);
                }
            });
        } finally {
            if (sourcePfd != null) {
                try {
                    sourcePfd.close();
                } catch (Exception ignored) {
                    // Already closed.
                }
            }
            if (pdfPfd != null) {
                try {
                    pdfPfd.close();
                } catch (Exception ignored) {
                    // Already closed.
                }
            }
            if (tempFile != null) {
                //noinspection ResultOfMethodCallIgnored
                tempFile.delete();
            }
            client.disconnect();
        }
    }

    private boolean isCancelledOnMain(final PrintJob printJob) throws Exception {
        return callOnMain(new Callable<Boolean>() {
            @Override
            public Boolean call() {
                return printJob.isCancelled();
            }
        });
    }

    /** Runs a PrintJob method on the main thread (required by the framework) and returns its result. */
    private <T> T callOnMain(Callable<T> action) throws Exception {
        if (Looper.myLooper() == Looper.getMainLooper()) {
            return action.call();
        }
        FutureTask<T> task = new FutureTask<>(action);
        mainHandler.post(task);
        try {
            return task.get();
        } catch (ExecutionException e) {
            Throwable cause = e.getCause();
            if (cause instanceof Exception) {
                throw (Exception) cause;
            }
            if (cause instanceof Error) {
                throw (Error) cause;
            }
            throw e;
        }
    }

    private static Bitmap renderPageMono(PdfRenderer.Page page) {
        int pageWidth = page.getWidth();
        int pageHeight = page.getHeight();
        if (pageWidth <= 0 || pageHeight <= 0) {
            return null;
        }
        int width = IposPrinterClient.PRINTER_WIDTH_DOTS;
        int height = Math.max(1, Math.round((float) pageHeight * width / pageWidth));

        Bitmap source = Bitmap.createBitmap(width, height, Bitmap.Config.ARGB_8888);
        try {
            source.eraseColor(Color.WHITE);
            page.render(source, null, null, PdfRenderer.Page.RENDER_MODE_FOR_PRINT);
            return ThermalRenderer.toMonochromeAndTrim(source);
        } finally {
            source.recycle();
        }
    }
}
