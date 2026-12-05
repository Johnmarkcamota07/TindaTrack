import sys
sys.path.insert(0, r'C:\Users\John Mark\AppData\Local\Packages\PythonSoftwareFoundation.Python.3.13_qbz5n2kfra8p0\LocalCache\local-packages\Python313\site-packages')
from pypdf import PdfReader, PdfWriter

SRC = r'C:/Users/John Mark/Downloads/TindaTrack_Revised_Project_Plan_updated.pdf'
reader = PdfReader(SRC)
writer = PdfWriter()
kept = []
for i, page in enumerate(reader.pages):
    text = page.extract_text().strip()
    # keep title page (i==0); drop pages with only header/footer text
    if i != 0 and 'Revised project plan' in text and len(text) < 120:
        print(f'dropping page {i+1}')
        continue
    writer.add_page(page)
    kept.append(i + 1)
with open(SRC, 'wb') as f:
    writer.write(f)
print('kept pages:', kept, '| new count:', len(writer.pages))
