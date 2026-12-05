import sys
sys.path.insert(0, r'C:\Users\John Mark\AppData\Local\Packages\PythonSoftwareFoundation.Python.3.13_qbz5n2kfra8p0\LocalCache\local-packages\Python313\site-packages')
from PIL import Image
import numpy as np

img = Image.open('s16_home_real.png')
print("Image opened successfully, size:", img.size)
