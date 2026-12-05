from PIL import Image
import numpy as np

img = Image.open('s16_home_real.png')
w, h = img.size
print(f"Image size: {w}x{h}")

# The bottom nav bar is around y=1450 to 1600.
# Find the center of the circular green POS button:
# Green color is approximately R<50, G>150, B>120 (teal)
arr = np.array(img)
y_slice = arr[1400:1550, :, :3]
# mask for the bright teal circle
mask = (y_slice[:, :, 0] < 50) & (y_slice[:, :, 1] > 180) & (y_slice[:, :, 2] > 140)
ys, xs = np.where(mask)
if len(xs) > 0:
    center_x = xs.mean()
    center_y = ys.mean() + 1400
    print(f"POS center: x={center_x:.1f}, y={center_y:.1f}")
else:
    print("POS circle not found with mask")
