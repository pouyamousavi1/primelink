# primelinkctl

The same engine without the window. It is also the project's test harness:
with no Xcode and no UI test tooling, this is how the device is probed and how
changes are checked against a real machine.

    swift run primelinkctl <command> [--host 192.168.22.24] [options]

## Looking

    status                 state, trays, supplies, the printer's own alerts
    trays                  which trays can fold, and why the others cannot
    get-attrs [--filter s] every IPP attribute, optionally filtered
                           --raw-out <path>  save the raw reply as a fixture
    jobs [--which …]       what is in the queue
    driver                 what the CUPS/Xerox route offers
    scan-caps              what the scanner can do
    inspect <pdf>          what a PDF really contains
    ink <pdf>              per-page ink coverage, for tuning blank detection
    identify               flash the panel to confirm the target machine

## Doing

    print <pdf>            make a booklet
      --finished <size>    finished page size (default A4, or 'match')
      --copies <n>         number of booklets
      --colour             colour instead of black and white
      --tray <name>        force a tray, normally chosen for you
      --rtl                right-to-left binding
      --max-sheets <n>     sheets per booklet (default 15)
      --dry-run            impose and show, but send nothing
      --validate-only      submit for validation only
      --out <dir>          where to write the imposed PDFs

    nup <pdf> --per-sheet 2|4|6|9|16 [--borders] [--out f.pdf]

    scan                   scan to a PDF on this Mac
      --source feeder|platen    --duplex
      --colour colour|grey|mono --dpi 200|300|400|600
      --size A4|A3|Letter       --jpeg
      --out <name>

## Probing

These exist because guessing about a device's behaviour is how you waste paper.

    validate               the Validate-Job matrix: every attribute combination
                           the app can produce, checked against the real
                           firmware. Consumes no paper, and is how every
                           finishing option was confirmed before it reached a
                           menu

    calibrate              the test print that settles what no manual states —
                           whether the device imposes, which duplex flip axis is
                           right, rotation, sheet order
      --pages <n>          source pages (default 4)
      --max-sides <n>      truncate to n sheet sides (1 = front only)
      --submit             actually send it
      --validate-only      submit for validation but do not print
      --one-sided          simplex, no finishing: the geometry probe
      --flip-back          rotate back sides 180, if duplex proves inverted
      --clockwise          rotate sheets the other way
      --safe-area          shrink to clear the unprintable border
      --creep / --gutter <pt>

The calibration pages carry more than page numbers: the words TOP and BOTTOM
(numerals alone read plausibly upside down), a solid square top-left and an open
circle top-right (they differ under mirroring, which a rotation check would
miss), registration crosses inset exactly 10 mm, and a label saying where each
page is expected to land.
