import sys
sys.path.insert(0, r'C:\Users\John Mark\AppData\Local\Packages\PythonSoftwareFoundation.Python.3.13_qbz5n2kfra8p0\LocalCache\local-packages\Python313\site-packages')
from PIL import Image
import numpy as np

img = Image.open('s16_home_real.png')
arr = np.array(img)
# Find POS button: teal color around bottom center (x ~ 250 to 470, y ~ 1400 to 1580)
region = arr[1400:1580, 260:460, :3]
mask = (region[:, :, 0] < 80) & (region[:, :, 1] > 160) & (region[:, :, 2] > 140)
ys, xs = np.where(mask)
if len(xs) > 0:
    cx = xs.mean() + 260
    cy = ys.mean() + 1400
    print(f"POS center found at x={cx}, y={cy}")
else:
    print("Not found")
