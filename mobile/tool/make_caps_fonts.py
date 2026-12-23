#!/usr/bin/env python3
"""Rebuild the two interface-only capitals fonts. Needs fonttools.

capturethis.com sets its headlines and menu in capitals. These copies draw
lowercase letters as capitals, so the app's words stay normal words for
VoiceOver, search and tests. Run from `mobile/`.
"""
from fontTools.subset import Options, Subsetter
from fontTools.ttLib import TTFont
from fontTools.varLib.instancer import instantiateVariableFont

FONTS = "assets/fonts/"
LATIN = [*range(0x20, 0x250), *range(0x2010, 0x2040), 0x20AC, 0x2122, 0x2192]


def caps(source, target, family, weight=None):
    font = TTFont(FONTS + source, recalcTimestamp=False)
    if weight is not None:
        font = instantiateVariableFont(font, {"wght": weight})
    options = Options()
    options.layout_features = ["kern", "mark", "mkmk", "ccmp", "tnum"]
    options.name_IDs = ["*"]
    subsetter = Subsetter(options)
    subsetter.populate(unicodes=LATIN)
    subsetter.subset(font)
    for table in font["cmap"].tables:
        for code in list(table.cmap):
            upper = chr(code).upper()
            if len(upper) == 1 and ord(upper) in table.cmap:
                table.cmap[code] = table.cmap[ord(upper)]
    for record in list(font["name"].names):
        if record.nameID in (1, 4, 16):
            record.string = family
        elif record.nameID == 6:
            record.string = family.replace(" ", "")
    font.save(FONTS + target)


caps("ArchivoExpanded-ExtraBold.ttf", "CaptureHeadline.ttf", "Capture Headline")
caps("Geist-Variable.ttf", "CaptureMenu.ttf", "Capture Menu", weight=450)
