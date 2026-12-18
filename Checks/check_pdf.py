#!/usr/bin/env python3
"""Run with Python 3. Optional path to a real, exported condition report requires pdfplumber.

Checks the Swift source's header geometry. Reference character widths are measured in
Helvetica Bold, in em units. The app also checks UIFont widths in debug builds.
This source check does not run UIKit. The optional PDF check reads actual glyph positions.
"""
from itertools import accumulate
from pathlib import Path
import argparse
import json
import re

SOURCE = Path(__file__).resolve().parents[1] / 'Beleef/Export/FieldPDF.swift'
ADVANCES = {'Item': 2.056, 'Clean': 2.723, 'Undamaged': 5.723, 'Working': 4.000,
            'Photo references': 8.169}
SOURCE_TEXT = SOURCE.read_text(encoding='utf-8')


def value(name):
    line = re.search(r'\blet ' + name + r'(?:\s*:\s*[^=\n]+)?\s*=\s*(.+)$', SOURCE_TEXT, re.M)
    if not line:
        raise ValueError(f'Cannot find Swift field {name}')
    return json.loads(line.group(1))


def verify(condition, message):
    if not condition:
        raise ValueError(message)


def source_layout():
    headers, widths, size, inset = map(value, ('headings', 'columns', 'headingSize', 'inset'))
    verify(headers == list(ADVANCES), 'Unexpected or missing inspection headings')
    verify(len(widths) == len(headers), 'Every column needs a heading')
    verify(inset >= 4 and size >= 10, 'Insufficient padding or small font')
    verify(sum(widths) == value('width') == value('right') - value('x'), 'Width mismatch')
    edges = list(accumulate(widths, initial=value('x')))
    bounds = {}
    for i, name in enumerate(headers):
        begin, end = edges[i] + inset, edges[i + 1] - inset
        verify(ADVANCES[name] * size * 1.15 <= end - begin, f'Insufficient space for {name}')
        bounds[name] = (begin, end)
    verify('context.clip(to: rect)' in SOURCE_TEXT, 'Missing clip guard')
    verify('let w = pair.1 - Self.inset * 2' in SOURCE_TEXT
           and 'line(pair.0, left + Self.inset, y + 6, w,' in SOURCE_TEXT
           and 'left += pair.1' in SOURCE_TEXT, 'Review header positioning code')
    print('PASS: 5 separate columns, full labels, 15% allowance over reference font widths.')
    return bounds


def inspect_pdf(path, bounds, expected_water=None, expected_ni=None):
    import pdfplumber
    rows = 0
    water_found = ni_found = False
    with pdfplumber.open(path) as document:
        for page in document.pages:
            words = page.extract_words(x_tolerance=1, y_tolerance=2)
            if expected_water or expected_ni:
                for row_text in (page.extract_text() or '').splitlines():
                    row_text = ' '.join(row_text.split())
                    if expected_water and row_text.endswith('Water meter (manual): ' + expected_water):
                        water_found = True
                    if expected_ni and row_text.startswith(expected_ni + ' NI NI '):
                        ni_found = True
            for word in words:
                x0, _ = bounds['Item']
                if word['text'] != 'Item' or abs(word['x0'] - x0) > 3:
                    continue
                row = [w for w in words if abs(w['top'] - word['top']) < 2]
                for name, (left, right) in bounds.items():
                    inside = [w for w in row if w['x0'] >= left - 2 and w['x1'] <= right + 2]
                    actual = ' '.join(w['text'] for w in sorted(inside, key=lambda w: w['x0']))
                    verify(actual == name, f'Page {page.page_number}, expected {name!r}, found {actual!r}')
                rows += 1
    verify(rows > 0, 'No readable inspection table heading found in the supplied PDF')
    verify(not expected_water or water_found, 'Manual water field did not match')
    verify(not expected_ni or ni_found, 'Expected NI row was missing')
    print(f'PASS: {rows} inspection headings checked against PDF glyph positions.')


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('exported_report', type=Path, nargs='?')
    parser.add_argument('--expect-water', help='Exact manually typed reading, e.g. 123.45')
    parser.add_argument('--expect-ni', help='Exact short item name expected to have NI for Clean and Undamaged')
    args = parser.parse_args()
    if (args.expect_ni or args.expect_water) and not args.exported_report:
        parser.error('Provide the exported condition report PDF to check manual entries')
    layout = source_layout()
    if args.exported_report:
        inspect_pdf(args.exported_report, layout, args.expect_water, args.expect_ni)
