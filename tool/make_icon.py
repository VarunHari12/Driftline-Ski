"""Driftline launcher art. Run from the root with Python 3 and Pillow installed."""
from PIL import Image, ImageDraw
from pathlib import Path
icon=Image.new('RGB',(1024,1024),'#071628');draw=ImageDraw.Draw(icon);draw.ellipse((647,180,801,334),'#ffc477');draw.polygon([(92,727),(448,191),(636,489),(716,383),(941,727),(817,727),(711,552),(630,661),(444,361),(213,727)],fill='#effbff');draw.line([(452,513),(393,617),(540,675),(399,815)],fill='#60f8e1',width=68,joint='curve');icon.save('assets/icon/icon.png');
for p in [*Path('ios/Runner/Assets.xcassets/AppIcon.appiconset').glob('*.png'),*Path('watch/Assets.xcassets/AppIcon.appiconset').glob('*.png'),*Path('android/app/src/main/res').glob('mipmap-*/ic_launcher.png')]:
    icon.resize(Image.open(p).size,Image.Resampling.LANCZOS).save(p)
for p in Path('android/app/src/main/res').glob('drawable-*/ic_launcher_*.png'):
    dst=Image.new('RGBA',icon.size, '#071628' if 'background' in p.name else (0,0,0,0))
    if 'background' not in p.name:
        fg=icon.convert('RGBA');fg.putalpha(icon.convert('L').point(lambda x: 255 if x>50 else 0))
        if 'monochrome' in p.name:
            mono=Image.new('RGBA',icon.size,'white');mono.putalpha(fg.getchannel('A'));fg=mono
        dst.alpha_composite(fg.resize((704,704),Image.Resampling.LANCZOS),(160,160))
    dst.resize(Image.open(p).size,Image.Resampling.LANCZOS).save(p)
