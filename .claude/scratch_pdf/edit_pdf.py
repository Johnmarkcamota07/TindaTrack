import sys
sys.path.insert(0, r'C:\Users\John Mark\AppData\Local\Packages\PythonSoftwareFoundation.Python.3.13_qbz5n2kfra8p0\LocalCache\local-packages\Python313\site-packages')

import io
from pypdf import PdfReader, PdfWriter
from reportlab.pdfgen import canvas
from reportlab.pdfbase import pdfmetrics
from reportlab.pdfbase.ttfonts import TTFont

SRC = r'C:\Users\John Mark\Downloads\TindaTrack_Revised_Project_Plan.pdf'
DST = r'C:\Users\John Mark\Downloads\TindaTrack_Revised_Project_Plan_updated.pdf'

pdfmetrics.registerFont(TTFont('ArialMT', r'C:\Windows\Fonts\arial.ttf'))

L1 = 'A low-stock warning must use one documented threshold rule consistently.'
L2 = 'The threshold is a user-inputted amount per product, not a percentage; initial default is 5.'

buf = io.BytesIO()
c = canvas.Canvas(buf, pagesize=(612, 792))
c.setFillColorRGB(1, 1, 1)
c.rect(66, 48, 500, 38, fill=1, stroke=0)
c.setFillColorRGB(0, 0, 0)
c.setFont('ArialMT', 12)
c.drawString(72.7, 73.04, L1)
c.drawString(72.7, 56.48, L2)
c.save()
buf.seek(0)

overlay = PdfReader(buf)
writer = PdfWriter(clone_from=SRC)
page = writer.pages[3]
page.merge_page(overlay.pages[0])

with open(DST, 'wb') as f:
    writer.write(f)
print('written', DST)
