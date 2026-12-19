package net.hisgc.posprinter;

import android.graphics.Bitmap;
import android.graphics.Canvas;
import android.graphics.Color;
import android.graphics.Paint;
import android.graphics.Typeface;

/**
 * Converts rendered page bitmaps into pure black/white bitmaps for the iPOS
 * printer. The printer service treats any pixel that is not exactly white
 * (0xFFFFFFFF) as a printed dot, so antialiased/gray pixels must be
 * thresholded here or the whole page turns black.
 */
final class ThermalRenderer {

    private static final int BLACK_THRESHOLD = 176;

    private ThermalRenderer() {
    }

    /**
     * Returns a monochrome copy of {@code src} with blank trailing rows
     * trimmed, or null when the page has no printable pixels.
     */
    static Bitmap toMonochromeAndTrim(Bitmap src) {
        int width = src.getWidth();
        int height = src.getHeight();
        int[] pixels = new int[width * height];
        src.getPixels(pixels, 0, width, 0, 0, width, height);

        int lastContentRow = -1;
        for (int y = 0; y < height; y++) {
            int rowOffset = y * width;
            boolean rowHasContent = false;
            for (int x = 0; x < width; x++) {
                int color = pixels[rowOffset + x];
                int alpha = (color >>> 24) & 0xFF;
                int r = (color >> 16) & 0xFF;
                int g = (color >> 8) & 0xFF;
                int b = color & 0xFF;
                if (alpha < 255) {
                    // Composite over white background.
                    r = (r * alpha + 255 * (255 - alpha)) / 255;
                    g = (g * alpha + 255 * (255 - alpha)) / 255;
                    b = (b * alpha + 255 * (255 - alpha)) / 255;
                }
                int luminance = (r * 299 + g * 587 + b * 114) / 1000;
                if (luminance < BLACK_THRESHOLD) {
                    pixels[rowOffset + x] = Color.BLACK;
                    rowHasContent = true;
                } else {
                    pixels[rowOffset + x] = Color.WHITE;
                }
            }
            if (rowHasContent) {
                lastContentRow = y;
            }
        }

        if (lastContentRow < 0) {
            return null;
        }

        int outHeight = lastContentRow + 1;
        Bitmap out = Bitmap.createBitmap(width, outHeight, Bitmap.Config.ARGB_8888);
        out.setPixels(pixels, 0, width, 0, 0, width, outHeight);
        return out;
    }

    /** Small self-test card for the companion app's "Test print" button. */
    static Bitmap renderTestCard() {
        int width = IposPrinterClient.PRINTER_WIDTH_DOTS;
        int height = 240;
        Bitmap bitmap = Bitmap.createBitmap(width, height, Bitmap.Config.ARGB_8888);
        Canvas canvas = new Canvas(bitmap);
        canvas.drawColor(Color.WHITE);

        Paint paint = new Paint(Paint.ANTI_ALIAS_FLAG);
        paint.setColor(Color.BLACK);
        paint.setTypeface(Typeface.MONOSPACE);

        paint.setTextSize(24);
        paint.setTypeface(Typeface.create(Typeface.MONOSPACE, Typeface.BOLD));
        canvas.drawText("HIGHLINK POS PRINTER", 20, 42, paint);

        paint.setTypeface(Typeface.MONOSPACE);
        paint.setTextSize(20);
        canvas.drawText("Built-in 58mm thermal printer", 20, 82, paint);
        canvas.drawText("--------------------------------", 4, 112, paint);
        canvas.drawText("Test print: OK", 20, 148, paint);
        canvas.drawText("Device: " + android.os.Build.MODEL, 20, 180, paint);
        canvas.drawText("--------------------------------", 4, 212, paint);

        Bitmap mono = toMonochromeAndTrim(bitmap);
        bitmap.recycle();
        return mono;
    }
}
