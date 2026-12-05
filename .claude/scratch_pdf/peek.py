import sys
sys.path.insert(0, r'C:\Users\John Mark\AppData\Local\Packages\PythonSoftwareFoundation.Python.3.13_qbz5n2kfra8p0\LocalCache\local-packages\Python313\site-packages')
from pypdf import PdfReader

r = PdfReader(r'C:/Users/John Mark/Downloads/TindaTrack_Revised_Project_Plan_updated.pdf')
for i in (0, 5, 9):
    t = r.pages[i].extract_text().strip()
    print(f'--- page {i+1} ---')
    print(repr(t[:300]))
    print()
