PrimeLink
=========

A Mac app for the Xerox PrimeLink C9065: booklets, printing, scanning, the job
queue and printer status in one window.

INSTALLING
----------

Drag PrimeLink onto the Applications folder in this window.


FIRST LAUNCH — PLEASE READ
--------------------------

This app is signed, but not with a paid Apple Developer certificate, so macOS
will refuse to open it the first time and may claim it is "damaged". It is not.
That message is what Gatekeeper says about any app it cannot trace to a
registered developer.

To open it, after dragging it to Applications, run this once in Terminal:

    xattr -d com.apple.quarantine /Applications/PrimeLink.app

Then open it normally. You only need to do this once.

(Right-clicking and choosing Open does not work for this kind of signature —
the Terminal command above is the reliable route.)


WHAT IT NEEDS
-------------

  - macOS 14 or later. Universal: runs on Apple silicon and Intel.
  - The printer reachable on the same network. The app asks for permission to
    find devices on the local network the first time it runs — it needs this to
    reach the printer at all, and it talks to nothing else.

Set the printer's address at the bottom of the sidebar.


WHAT IT DOES
------------

  Print    Booklets that work out their own paper size, tray and page order.
           Drop in any PDF, choose the finished page size, and it scales to fit
           without cropping. Plus staple, punch, covers on their own stock,
           pages per sheet, and secure print.

  Scan     Flatbed or the duplex feeder, up to A3, straight to a PDF in your
           Downloads folder, with blank sides dropped automatically.

  Jobs     What is in the queue, with hold, release and cancel.

  Printer  What is in each tray and which way round it feeds, toner and drum
           levels, and the printer's own alerts.
