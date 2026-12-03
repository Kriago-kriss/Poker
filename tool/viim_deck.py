# Колода «ВИИМ» из PDF для печати (12 страниц A4: лица по 9 на странице, на чётных - рубашки).
# Порядок лиц в PDF: пики, червы, трефы, бубны; в каждой масти 2..10, J, Q, K, A.
# Запуск: python3 tool/viim_deck.py Poker_52_Final_A4.pdf
import hashlib, os, subprocess, sys, tempfile
from collections import Counter
from PIL import Image

PDF = sys.argv[1]
OUT = 'assets/decks/viim'
# Покрупнее, чем у других колод: на картах фотографии, их рассматривают в крупном просмотре.
W_OUT, H_OUT = 360, 504
os.makedirs(OUT, exist_ok=True)

with tempfile.TemporaryDirectory() as tmp:
    subprocess.run(['pdfimages', '-j', PDF, os.path.join(tmp, 'img')], check=True)
    files = sorted(os.path.join(tmp, f) for f in os.listdir(tmp))
    digest = {f: hashlib.md5(open(f, 'rb').read()).hexdigest() for f in files}
    # Рубашка - картинка, которая повторяется на всех чётных страницах.
    back_hash = Counter(digest.values()).most_common(1)[0][0]
    back = next(f for f in files if digest[f] == back_hash)
    faces = [f for f in files if digest[f] != back_hash]
    assert len(faces) == 52, len(faces)

    codes = [r + s for s in 'shcd' for r in '23456789TJQKA']
    for code, f in zip(codes, faces):
        im = Image.open(f).convert('RGB')
        w, h = im.size
        # Внутри тёмной рамки карты (рамку рисует сама игра), ровно 1:1.4.
        left, right = round(w * 17 / 750), round(w * 733 / 750)
        height = (right - left) * 1.4
        top = (h - height) / 2
        card = im.crop((left, round(top), right, round(top + height)))
        card.resize((W_OUT, H_OUT), Image.LANCZOS).save(f'{OUT}/{code}.webp', quality=86, method=6)
    Image.open(back).convert('RGB').resize((400, 560), Image.LANCZOS).save(f'{OUT}/back.webp', quality=88, method=6)
print('готово:', len(os.listdir(OUT)), 'файлов в', OUT)
