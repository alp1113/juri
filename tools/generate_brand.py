"""Render the Jüri typographic app mark at native platform icon sizes."""
from pathlib import Path
from PIL import Image, ImageDraw, ImageFont
import json
root=Path(__file__).resolve().parents[1]
image=Image.new('RGB',(1024,1024),'#101211');draw=ImageDraw.Draw(image)
font=ImageFont.truetype(str(root/'assets/fonts/Manrope.ttf'),340)
try:font.set_variation_by_axes([800])
except OSError:pass
draw.text((506,472),'jüri',font=font,fill='#F4F2E8',anchor='mm',stroke_width=2)
draw.rounded_rectangle((439,743,585,755),radius=6,fill='#DCC58C')
image.save(root/'assets/app-icon.png')
icons=root/'ios/Runner/Assets.xcassets/AppIcon.appiconset'
for entry in json.loads((icons/'Contents.json').read_text())['images']:
 if 'filename' not in entry:continue
 size=round(float(entry['size'].split('x')[0])*float(entry['scale'].rstrip('x')))
 image.resize((size,size),Image.Resampling.LANCZOS).save(icons/entry['filename'])
for bucket,size in {'mdpi':48,'hdpi':72,'xhdpi':96,'xxhdpi':144,'xxxhdpi':192}.items():
 image.resize((size,size),Image.Resampling.LANCZOS).save(root/f'android/app/src/main/res/mipmap-{bucket}/ic_launcher.png')
for file,size in {'Icon-192.png':192,'Icon-512.png':512,'Icon-maskable-192.png':192,'Icon-maskable-512.png':512}.items():
 image.resize((size,size),Image.Resampling.LANCZOS).save(root/'web/icons'/file)
image.resize((32,32),Image.Resampling.LANCZOS).save(root/'web/favicon.png')
