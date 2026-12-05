import sys
sys.path.insert(0, r'C:\Users\John Mark\AppData\Local\Packages\PythonSoftwareFoundation.Python.3.13_qbz5n2kfra8p0\LocalCache\local-packages\Python313\site-packages')
import pypdfium2 as pdfium
import numpy as np

pdf = pdfium.PdfDocument(r'C:/Users/John Mark/Downloads/TindaTrack_Revised_Project_Plan_updated.pdf')
for i in range(len(pdf)):
    img = pdf[i].render(scale=0.25).to_pil().convert('L')
    a = np.asarray(img)
    dark = int((a < 200).sum())
    print(f'page {i+1}: dark_px={dark}, size={img.size}')
