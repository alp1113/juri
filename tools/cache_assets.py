"""Bundle public source artwork for offline use; preserves source URLs in data/app.json."""
import concurrent.futures,json,pathlib,urllib.request
root=pathlib.Path(__file__).resolve().parents[1]
x=json.loads((root/'data/app.json').read_text())
jobs=[(c['logo_url'],root/'assets/clubs'/f"{c['id']}.png") for c in x['clubs'] if c.get('logo_url')]
jobs += [(s['photos'][0],root/'assets/stadiums'/f"{s['club_id']}.jpg") for s in x['stadiums'] if s.get('photos')]
jobs += [('https://raw.githubusercontent.com/google/fonts/main/ofl/barlowcondensed/BarlowCondensed-Bold.ttf',root/'assets/fonts/BarlowCondensed-Bold.ttf'),('https://raw.githubusercontent.com/google/fonts/main/ofl/manrope/Manrope%5Bwght%5D.ttf',root/'assets/fonts/Manrope.ttf'),('https://raw.githubusercontent.com/google/fonts/main/ofl/manrope/OFL.txt',root/'assets/fonts/Manrope-OFL.txt'),('https://raw.githubusercontent.com/google/fonts/main/ofl/barlowcondensed/OFL.txt',root/'assets/fonts/BarlowCondensed-OFL.txt')]
def fetch(job):
 url,path=job
 if path.exists(): return
 try:
  req=urllib.request.Request(url,headers={'User-Agent':'Mozilla/5.0'})
  with urllib.request.urlopen(req,timeout=30) as response: path.write_bytes(response.read())
  print('Saved',path.relative_to(root))
 except Exception as e: print('Failed',path.name,str(e)); return False
 return True
with concurrent.futures.ThreadPoolExecutor(max_workers=8) as pool:
 results=list(pool.map(fetch,jobs))
if False in results: raise SystemExit(1)
