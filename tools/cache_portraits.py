"""Cache larger renditions of existing portrait URLs where the source provides them."""
import json,pathlib,urllib.request,concurrent.futures,io
from PIL import Image
root=pathlib.Path(__file__).resolve().parents[1]
folder=root/'assets/portraits';folder.mkdir(exist_ok=True)
players=json.loads((root/'data/app.json').read_text())['players']
featured={'2690888','2217597','2823881','2685640','2419707','1048397'}
manifest={}
def fetch(p):
 url=p.get('photo_url')
 if not url or p['id'] not in featured:return
 url=url.replace('/medium/','/big/')
 try:
  req=urllib.request.Request(url,headers={'User-Agent':'Mozilla/5.0'})
  raw=urllib.request.urlopen(req,timeout=20).read()
  im=Image.open(io.BytesIO(raw))
  if im.width<=100:return
  path=folder/(p['id']+'.'+im.format.lower())
  path.write_bytes(raw)
  manifest[p['id']]={'asset':str(path.relative_to(root)),'source':url,'width':im.width,'height':im.height}
  print(p['display_name'],im.size)
 except Exception as e:print(p['id'],str(e))
with concurrent.futures.ThreadPoolExecutor(max_workers=6) as pool:list(pool.map(fetch,players))
(folder/'manifest.json').write_text(json.dumps(manifest,ensure_ascii=False,indent=2))
