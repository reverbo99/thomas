package net.hisgc.posprinter;

import android.print.PrintAttributes;
import android.print.PrinterCapabilitiesInfo;
import android.print.PrinterId;
import android.print.PrinterInfo;
import android.printservice.PrintService;
import android.printservice.PrinterDiscoverySession;

import java.util.ArrayList;
import java.util.List;

/**
 * Publishes the built-in 58mm iPOS thermal printer to Android's print
 * framework so it appears in Chrome's / Android's print destination list.
 */
final class PosPrinterDiscoverySession extends PrinterDiscoverySession {

    static final String PRINTER_LOCAL_ID = "pos_thermal_58mm";

    // 80mm x 180mm matches the site's receipt/ticket @page CSS.
    private static final PrintAttributes.MediaSize RECEIPT_80x180 =
            new PrintAttributes.MediaSize("pos_80x180", "80mm receipt roll", 3150, 7087);
    private static final PrintAttributes.MediaSize ROLL_58x200 =
            new PrintAttributes.MediaSize("pos_58x200", "58mm thermal roll", 2283, 7874);
    private static final PrintAttributes.Resolution RESOLUTION_203_DPI =
            new PrintAttributes.Resolution("pos_203dpi", "203 dpi", 203, 203);

    private final PrintService printService;

    PosPrinterDiscoverySession(PrintService printService) {
        this.printService = printService;
    }

    @Override
    public void onStartPrinterDiscovery(List<PrinterId> priorityList) {
        publishPrinters();
    }

    @Override
    public void onStopPrinterDiscovery() {
        // Printers stay published.
    }

    @Override
    public void onValidatePrinters(List<PrinterId> printerIds) {
        publishPrinters();
    }

    @Override
    public void onStartPrinterStateTracking(PrinterId printerId) {
        publishPrinters();
    }

    @Override
    public void onStopPrinterStateTracking(PrinterId printerId) {
        // Nothing to stop.
    }

    @Override
    public void onDestroy() {
        // Nothing to release.
    }

    private void publishPrinters() {
        if (isDestroyed()) {
            return;
        }
        PrinterId printerId = printService.generatePrinterId(PRINTER_LOCAL_ID);

        PrintAttributes.MediaSize[] sizes = {
                RECEIPT_80x180,
                ROLL_58x200,
                PrintAttributes.MediaSize.ISO_A4,
                PrintAttributes.MediaSize.ISO_A4.asLandscape(),
        };

        PrinterCapabilitiesInfo.Builder capsBuilder = new PrinterCapabilitiesInfo.Builder(printerId)
                .addResolution(RESOLUTION_203_DPI, true)
                .setMinMargins(PrintAttributes.Margins.NO_MARGINS)
                .setColorModes(
                        PrintAttributes.COLOR_MODE_MONOCHROME,
                        PrintAttributes.COLOR_MODE_MONOCHROME)
                .setDuplexModes(
                        PrintAttributes.DUPLEX_MODE_NONE,
                        PrintAttributes.DUPLEX_MODE_NONE);

        for (int i = 0; i < sizes.length; i++) {
            capsBuilder.addMediaSize(sizes[i], i == 0);
        }

        PrinterCapabilitiesInfo capabilities = capsBuilder.build();

        List<PrinterInfo> printers = new ArrayList<>();
        printers.add(new PrinterInfo.Builder(printerId, "POS Thermal Printer", PrinterInfo.STATUS_IDLE)
                .setDescription("Built-in 58mm thermal printer")
                .setCapabilities(capabilities)
                .build());
        addPrinters(printers);
    }
}
