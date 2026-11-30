import sys

PARAGRAPHS = 260
ROWS = 120


def paragraph(n):
    words = " ".join("word%d" % ((n * 7 + k) % 91) for k in range(70))
    return '<p style="margin:0 0 12px 0;font-size:16px;line-height:1.5">%d. %s <a href="#p%d">link</a></p>' % (n, words, n)


def table():
    rows = "".join(
        '<tr><td style="border:1px solid #a2a9b1;padding:4px">row %d</td><td style="border:1px solid #a2a9b1;padding:4px;background:#f8f9fa">%d</td><td style="border:1px solid #a2a9b1;padding:4px">value %d</td></tr>' % (r, r * 3, r * 7)
        for r in range(ROWS)
    )
    return '<table style="border-collapse:collapse;width:100%%">%s</table>' % rows


def main():
    body = "".join(paragraph(n) + (table() if n % 60 == 59 else "") for n in range(PARAGRAPHS))
    script = (
        "addEventListener('keydown',function(e){dump('FXKEY '+e.key+'\\n');});"
        "addEventListener('wheel',function(e){dump('FXWHEEL '+e.deltaY+' mode='+e.deltaMode+'\\n');});"
        "addEventListener('scroll',function(){dump('FXSCROLL '+scrollY+' t='+Math.round(performance.now())+'\\n');});"
        "addEventListener('resize',function(){dump('FXRESIZE '+innerWidth+'x'+innerHeight+'\\n');});"
        "dump('FXLOAD h='+document.body.scrollHeight+'\\n');dump('FXSIZE '+innerWidth+'x'+innerHeight+'\\n');"
    )
    sys.stdout.write('<html><body style="margin:0 auto;max-width:1100px;font-family:sans-serif">%s<script>%s</script></body></html>' % (body, script))


main()
