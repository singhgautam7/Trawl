"""One-off: builds assets/settings.json from the study catalogue, HANDOFF's page map and the board text.
Kept for provenance. After this, assets/settings.json is the source and is edited by hand."""
import re, json, html, os, sys
CAT, HAND, DOM = sys.argv[1:4]
LATER = {'br.webrtc','br.userscripts','br.passwords','br.translate','br.reader','pl.enabled','pl.minimize'}
CUT = LATER | {'pv.crash'}
UI = {'ui.theme','ui.accent','ui.dynamicColor','ui.black','ui.density','ui.nameLines','ui.progressText','ui.showParts',
      'ui.listTabs','ui.listFilters','ui.sortOrder','ui.groupBy','ui.fabLayout','ui.reduceMotion','ui.haptics'}
norm = lambda s: re.sub(r'\s+',' ',html.unescape(s).replace('’',"'").replace('\u00a0',' ')).strip()
UNITS = {'KiB':1024,'MiB':1<<20,'GiB':1<<30,'KiB/s':1024,'MiB/s':1<<20,'GiB/s':1<<30,'ms':1,'s':1000,'min':60000}
def val(s):
    s=s.strip().strip('`'); m=re.fullmatch(r'(\d+(?:\.\d+)?) ?(KiB/s|MiB/s|GiB/s|KiB|MiB|GiB|ms|s|min)',s)
    if m: return int(float(m[1])*UNITS[m[2]])
    if re.fullmatch(r'\d+',s): return int(s)
    w=re.findall(r'[A-Za-z0-9.]+',s); return (w[0].lower()+''.join(x[:1].upper()+x[1:] for x in w[1:])) if w else ''
def split(s): return [x.strip() for x in re.split(r'[,;] (?![^()]*\))',s) if x.strip()]
page={}
h=open(HAND).read(); h=h[h.index('## 7.'):h.index('## 8.')]
for l in h.split('\n'):
    c=[x.strip() for x in l.strip().strip('|').split('|')]
    if len(c)==3 and '`' in c[2]:
        for k in re.findall(r'`([a-z]{1,3}\.[\w.]+\*?)`',c[2]): page[k]=(c[0],c[1])
sub={}
for f in os.listdir(DOM):
    if f.startswith(('Set','Backup')) and not f.startswith('Setup'):
        s=re.sub(r'<(script|style)[\s\S]*?</\1>','',open(DOM+'/'+f).read())
        for a,b in re.findall(r'font-weight: 600;[^>]*overflow-wrap: anywhere[^>]*>([^<]+)</div><div[^>]*font-size: 14px[^>]*>([^<]+)</div>',s): sub.setdefault(norm(a).lower(),norm(b))
out=[]
for l in open(CAT):
    if l.startswith('## 17'): break
    m=re.match(r'\| `([a-z][\w.]*(?:\.\*)?)` \|',l)
    if not m or m[1] in CUT: continue
    c=[x.strip() for x in re.split(r'(?<!\\)\|',l.strip().strip('|'))]
    k,label,typ,de,opt=c[0].strip('`'),c[1].replace('`',''),c[2],c[3].replace('`',''),c[4].replace('`','')
    r={'key':k,'label':label,'type':typ.split(' ')[0]}
    if label.lower() in sub: r['sub']=sub[label.lower()]
    r['page'],r['group']=page.get(k,('?','?')); r['store']='ui' if k in UI else 'engine'
    if typ=='toggle': r['default']=de.startswith('on')
    elif typ in('choice','multi'):
        r['options']=[{'v':val(o),'l':o} for o in split(opt)]; r['default']=de; r['raw']=opt
    elif typ in('action','screen'): pass
    else: r['default']=de; r['raw']=opt
    if k.startswith('tr.'): r['soon']=True
    out.append(r)
O=lambda *a:[{'v':v,'l':l} for v,l in a]
H=3600000; K=1024; M=K*K; G=M*K
def rng(lo,hi,step=1,unit=''): return {'min':lo,'max':hi,'step':step,'unit':unit}
FIX={
'dl.maxConcurrent':{'default':3,**rng(1,20)},'dl.parts':{'default':8,**rng(1,32)},'dl.minPartSize':{'default':524288},
'dl.speedLimit':{'default':0,**rng(0,G,1,'bytesPerSec'),'presets':[0,256*K,512*K,M,2*M,5*M,10*M]},
'dl.changedFile':{'options':O(('ask','Ask'),('restart','Restart from zero'),('keepBoth','Keep old copy and save new as a new file'))},
'dl.nonResumable':{'options':O(('ask','Ask'),('restart','Restart from zero'),('never','Never restart'))},
'dl.duplicateUrl':{'options':O(('ask','Ask'),('add','Add anyway'),('open','Open the existing one'))},
'dl.cleanupDays':{'default':0,**rng(0,365,1,'days'),'presets':[0,1,7,30,90]},
'dl.retry.perPart':{'default':5,**rng(0,20)},'dl.retry.baseDelay':{'default':2000,**rng(1000,60000,1000,'ms')},
'dl.retry.maxDelay':{'default':60000,**rng(10000,600000,10000,'ms')},'dl.retry.jobAttempts':{'default':12,**rng(1,100)},
'dl.retry.giveUpAfter':{'default':1800000,'options':O((300000,'5 min'),(900000,'15 min'),(1800000,'30 min'),(H,'1 h'),(6*H,'6 h'),(24*H,'24 h'),(0,'Never'))},
'q.addPosition':{'default':'end','options':O(('end','To the end'),('top','To the top'))},'q.hostLimit':{'default':16,**rng(1,64)},
'q.finishAction':{'default':'nothing','options':O(('nothing','Do nothing'),('close','Close Trawl if it is in the background'))},
'q.schedule.start':{'default':120},'q.schedule.stop':{'default':360},
'q.schedule.days':{'default':[1,2,3,4,5,6,7],'options':O((1,'Monday'),(2,'Tuesday'),(3,'Wednesday'),(4,'Thursday'),(5,'Friday'),(6,'Saturday'),(7,'Sunday'))},
'net.mobileAsk':{'default':0,'options':O((0,'Never ask'),(50*M,'Above 50 MB'),(200*M,'Above 200 MB'),(G,'Above 1 GB'))},
'net.connectTimeout':{'default':20000,**rng(5000,120000,5000,'ms')},'net.readTimeout':{'default':30000,**rng(10000,300000,10000,'ms')},
'net.userAgent':{'default':'default','options':O(('default','Default (Trawl)'),('mobile','Mobile Chrome'),('desktop','Desktop Chrome'),('custom','Custom'))},
'net.userAgentCustom':{'maxLength':256},'net.proxy.port':{'default':0,**rng(0,65535)},'net.proxy.password':{'secret':True},
'net.dns.mode':{'default':'system','options':O(('system','System'),('cloudflare','Cloudflare'),('google','Google'),('quad9','Quad9'),('custom','Custom'))},
'net.dataLimit.amount':{'default':2*G,**rng(100*M,100*G,M,'bytes'),'presets':[500*M,G,2*G,5*G,10*G,20*G]},
'net.dataLimit.scope':{'default':'trawl','options':O(('trawl','Trawl only'),('device','Whole phone'))},
'fs.defaultFolder':{'default':''},'fs.typeFolder.*':{'default':'','raw':'Videos, Music, Photos, Documents, Compressed, Programs, Torrents, Subtitles, Others'},
'fs.duplicate':{'options':O(('ask','Ask'),('number','Add a number'),('replace','Replace'),('skip','Skip'))},
'fs.tempLocation':{'options':O(('automatic','Automatic'),('target','Next to the file'),('phone','Phone storage'))},'fs.lowSpace':{'default':209715200,'options':O((0,'Off'),(50*M,'50 MB'),(200*M,'200 MB'),(500*M,'500 MB'),(G,'1 GB'),(2*G,'2 GB'))},
'fs.mediaLibrary':{'default':'show','options':O(('show','Show finished media'),('hide','Hide downloads'))},
'st.quality':{'default':'ask','options':O(('ask','Ask each time'),('highest','Highest'),('1080','1080p'),('720','720p'),('480','480p'),('360','360p'),('lowest','Lowest'))},
'st.audioLang':{'default':'device','options':O(('device','Phone’s language'),('original','Original'),('ask','Ask'))},
'st.subtitles':{'default':'device','options':O(('none','None'),('device','Phone’s language'),('all','All'))},
'st.container':{'default':'mp4','options':O(('mp4','MP4'),('ts','Keep as is (.ts)'))},'st.parallel':{'default':6,**rng(1,16)},
'st.missingSegment':{'default':'ask','options':O(('ask','Ask'),('stop','Stop with an error'),('skip','Skip and warn'))},
'nt.style':{'default':'combined','options':O(('combined','One for all'),('each','One per download'))},
'nt.lockScreen':{'default':'hideNames','options':O(('show','Show everything'),('hideNames','Hide file names'),('hideAll','Hide all'))},
'nt.clearFinished':{'options':O(('keep','Keep'),('hour','After 1 hour'),('opened','When opened'),('now','Immediately'))},
'nt.messages':{'default':'main','options':O(('all','All'),('main','Errors and completions'),('errors','Errors only'),('none','None'))},
'ov.info':{'default':['name','progress','speed','eta'],'options':O(('name','Name'),('progress','Progress'),('speed','Speed'),('eta','Time left'),('size','Size'))},
'ov.opacity':{'default':80,**rng(30,100,5,'%')},
'br.homepage':{'default':'start','options':O(('start','Start page'),('blank','Blank'),('bookmarks','Bookmarks'),('custom','Custom address'))},
'br.searchEngine':{'options':O(('google','Google'),('bing','Bing'),('duckduckgo','DuckDuckGo'),('brave','Brave Search'),('yandex','Yandex'),('baidu','Baidu'),('startpage','Startpage'),('custom','Custom'))},
'br.suggestions':{'default':'engine','options':O(('engine','Same as search engine'),('off','Off'))},'br.userAgentCustom':{'maxLength':256},
'br.newTabs':{'default':'front','options':O(('front','In front'),('back','In the background'),('ask','Ask'))},
'br.backNoHistory':{'default':'close','options':O(('close','Close tab'),('nothing','Do nothing'),('downloads','Go to downloads'))},
'br.darkMode':{'default':'app','options':O(('app','Follow app theme'),('on','Always on'),('off','Always off'))},'br.textSize':{'default':100,**rng(50,200,10,'%')},
'br.signals':{'default':[]},'br.clearOnExit':{'default':[]},'br.skipEditorFor':{'default':[],'options':O(('item','Tapping a found file'),('button','Download button in found files'),('image','Long press on an image'),('site','Downloads a site starts'))},
'br.perm':{'options':O(('ask','Ask'),('block','Block all'))},'br.popups':{'default':'block','options':O(('block','Block and show a bar'),('ask','Ask'),('allow','Allow'))},
'br.media.minSize':{'default':102400,'options':O((0,'Off'),(50*K,'50 KB'),(100*K,'100 KB'),(500*K,'500 KB'),(M,'1 MB'))},
'ad.lists':{'default':[],'options':[]},'ad.updateEvery':{'default':7,'options':O((1,'1 day'),(3,'3 days'),(7,'7 days'),(14,'14 days'),(30,'30 days'))},
'tr.port':{'default':0,**rng(0,65535)},'tr.discovery':{'default':['dht','lsd','pex','upnp','natpmp','utp'],'options':O(('dht','DHT'),('lsd','Local discovery'),('pex','Peer exchange'),('upnp','UPnP'),('natpmp','NAT-PMP'),('utp','uTP'))},
'tr.seedRatio':{'default':1.0,**rng(0,20,0.1)},'tr.seedMinutes':{'default':120,**rng(0,10080,10,'min')},'tr.maxActiveSeeds':{'default':2,**rng(0,10)},
'tr.maxConnections':{'default':200,**rng(20,1000,10)},'tr.maxPerTorrent':{'default':60,**rng(10,500,10)},'tr.uploadLimit':{'default':0,**rng(0,G,1,'bytesPerSec'),'presets':[0,64*K,256*K,M,5*M]},'tr.ipFilterFile':{'default':''},
'bg.batteryStop':{'type':'choice','default':0,'options':O((0,'Off'),*[(i,str(i)+'%') for i in range(5,85,5)])},
'bg.resumeAfterReboot':{'default':'remind','options':O(('remind','Remind me'),('scheduled','Only scheduled'),('nothing','Do nothing'))},
'ui.accent':{'label':'Theme family','default':'buoy','options':[]},'ui.language':{'options':O(('system','System'))},'ui.icon':{'options':O(('default','Default'))},
'ui.speedUnit':{'default':'bytes','options':O(('bytes','Bytes per second'),('bits','Bits per second'))},
'ui.progressText':{'default':'both','options':O(('both','Percent and size'),('size','Size only'),('percent','Percent only'))},
'ui.nameLines':{'default':2},'ui.listTabs':{'default':['all','downloading','queued','finished','failed'],'options':O(('all','All'),('downloading','Downloading'),('queued','Queued'),('paused','Paused'),('finished','Downloaded'),('failed','Failed'),('scheduled','Scheduled'),('missing','Missing file'))},
'ui.listFilters':{'default':['type'],'options':O(('type','File type'),('time','Time'))},
'ui.sortOrder':{'default':'newest','options':O(('newest','Newest first'),('oldest','Oldest first'),('name','Name'),('size','Size'),('custom','Custom'))},
'ui.fabLayout':{'default':'add','options':O(('add','Add only'),('both','Add and Browser'),('swapped','Browser and Add'))},
'ui.reduceMotion':{'label':'Motion','sub':'How much Trawl moves','type':'choice','default':'auto','options':O(('auto','Auto'),('expressive','Expressive'),('subtle','Subtle'),('off','Off'))},
'ui.dynamicColor':{'default':False},
'bk.include':{'default':['settings','downloads','bookmarks','history','sites','adRules','schedule'],'options':O(('settings','Settings'),('downloads','Download list'),('bookmarks','Bookmarks'),('history','History'),('sites','Site settings'),('adRules','My ad rules'),('schedule','Schedule'),('signins','Sign-ins'))},
'bk.autoFolder':{'default':''},'bk.keep':{'default':5,**rng(1,30)},
}
for r in out:
    f=FIX.get(r['key'],{}); r.update(f)
    if r.get('default')in('empty','none'): r['default']='' 
    if r['type']=='choice' and r['options'] and r['default'] not in [o['v'] for o in r['options']]:
        r['default']=next((o['v'] for o in r['options'] if str(o['l']).lower()==str(r['default']).lower()),None)
        assert r['default'] is not None, r
    if r['type'] in('slider','number'): assert 'min' in r and isinstance(r['default'],(int,float)), r
    if r['type']=='multi': assert isinstance(r['default'],list), r
    if r['type']=='time': assert isinstance(r['default'],int), r
    r.pop('raw',None)
assert all(r['page']!='?' for r in out), [r['key'] for r in out if r['page']=='?']
EXTRA=[{'key':'ui.expressive','label':'Expressive colours','sub':'Tints the background with the accent','type':'toggle','default':True,'page':'Appearance › Theme','group':'Colour','store':'ui'},
{'key':'ui.floatingHeader','label':'Floating header','sub':'Stays on screen as you scroll','type':'toggle','default':True,'page':'Appearance › Header','group':'Header','store':'ui'},
{'key':'ui.showPill','label':'Show the pill','sub':'When the header comes back','type':'choice','default':'always','options':O(('always','Always'),('scrollUp','Scroll up'),('onStop','On stop')),'page':'Appearance › Header','group':'Header','store':'ui'}]
out+=EXTRA
json.dump(out,open('assets/settings.json','w'),indent=1,ensure_ascii=False)
print(len(out),'no page:',[r['key'] for r in out if r['page']=='?'],'no sub:',[r['key'] for r in out if 'sub' not in r])
