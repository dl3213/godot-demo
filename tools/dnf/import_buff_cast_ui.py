"""86施放条与通用Buff释放声；默认预览，保持项目NPK直读。"""
import argparse
import hashlib
import json
import shutil
import struct
import xml.etree.ElementTree as ET
from pathlib import Path

def run(argv, api):
    p=argparse.ArgumentParser(description=__doc__)
    p.add_argument('--client-root',required=True)
    p.add_argument('--write',action='store_true')
    args=p.parse_args(argv)
    client=Path(args.client_root).resolve()
    if client != Path('C:/Workspace/game/神迹新生/客户端20260316/DNF').resolve():raise ValueError('仅允许86源')
    root=Path(api['PROJ_ROOT'])
    dest=root/'assets/dnf/ui/casting/npk'
    packs=[client/'ImagePacks2/sprite_common_etc.NPK',client/'SoundPacks/sounds_effect_magic.npk',client/'ImagePacks2/sprite_interface.NPK']
    key=(b'puchikon@neople dungeon and fighter '+b'DNF'*100)[:256]
    with packs[0].open('rb') as f:
        if f.read(16)!=b'NeoplePack_Bill\0':raise ValueError('无效NPK')
        entries=[]
        for _ in range(struct.unpack('<I',f.read(4))[0]):
            off,size=struct.unpack('<II',f.read(8))
            name=bytes(x^y for x,y in zip(f.read(256),key)).split(b'\0')[0].lower()
            if name==b'sprite/common/etc/castinggage.img':entries.append((off,size))
        if len(entries)!=1:raise ValueError('施放条IMG来源不唯一')
        off,size=entries[0];f.seek(off);image=f.read(size)
    if image[:17]!=b'Neople Image File' or struct.unpack_from('<II',image,24)!=(1,10):raise ValueError('施放条原始格式变化')
    offset=32
    for expected in [(52,4),(50,2),(59,9),(1,4)]:
        _,_,w,h,length=struct.unpack_from('<5I',image,offset)
        if (w,h)!=expected:raise ValueError('施放条源帧尺寸变化')
        offset+=36+length
    xml=ET.parse(client/'audio.xml').getroot()
    events={}
    for ident in ['MOON_CURTAIN_LIGHT','BUFF_ICON_SET','BUFF_LEAP','BUFF_INTUP']:
        node=next(n for n in xml.iter() if n.get('ID')==ident)
        file=node.get('FILE','').replace('\\','/').lower()
        if not file.startswith('sounds/effect/magic/'):raise ValueError('声音来源变化 '+ident)
        events[ident]=[{'file':Path(file).name,'channel':'sfx','weight':1.0,'npk':'sounds_effect_magic.npk'}]
    data={'version':3,'source_client':str(client),'npk':'sprite_common_etc.NPK',
        'npk_sha256':hashlib.sha256(packs[0].read_bytes()).hexdigest(),
        'img':'sprite/common/etc/castinggage.img','img_version':1,
        'img_sha256':hashlib.sha256(image).hexdigest(),
        'under_frame':0,'progress_frame':1,'decoration_frame':2,'cap_frame':3,
        'under_size':[52,4],'progress_size':[50,2],'decoration_size':[59,9],'cap_size':[1,4],
        'under_position':[-26,-1],'progress_position':[-25,0],'decoration_position':[-29,-3],
        'fill_pixels':50,'head_offset_y':-10,'completed_icon_ms':600,
        'casting_audio':['MOON_CURTAIN_LIGHT'],
        'completion_audio':['BUFF_ICON_SET'],
        'skill_release_audio':{'jumppowerup':['BUFF_LEAP'],'magicalattackup':['BUFF_INTUP']},
        'audio_root':'CastingUI',
        'packages':[{'name':x.name,'sha256':hashlib.sha256(x.read_bytes()).hexdigest()} for x in packs],
        'audio_xml_sha256':hashlib.sha256((client/'audio.xml').read_bytes()).hexdigest(),
        'code_evidence':{'gauge':'867da0..868021: image set0x27, frames0/2/1/3; X-25, fill=floor(elapsed*50/duration), cropped source fill and unscaled cap; load74ff9d CastingGage.img',
            'casting_audio':'858c0e switch state17 -> 8599d3; 859a92 reads casting time, 859bea starts gauge, 859c32 plays MOON_CURTAIN_LIGHT once on state entry (including >10ms casting branch); audio.xml -> magic/mcurtain_light.ogg, no LOOP_DELAY',
            'completion_audio':'929060..929353 BuffStartIcon/Glow/selfbuff_end, 92933b BUFF_ICON_SET',
            'specific_audio':'8538fd BUFF_LEAP;853aa3 BUFF_INTUP',
            'limits':'head is mapped to project Stay visible bounds; native dynamic actor height and stacking icon slots not fully reproduced; 600ms completion icon retained recording adaptation'},
        'reference_video':'C:/Users/Developer/Videos/屏幕录制/屏幕录制 2026-10-25 024825.mp4'}
    health={'npk':'sprite_interface.NPK','img':'sprite/interface/apcgage.img','under_frame':0,'progress_frame':1,
        'note':'Enemy HP art remains independent from CastingGage; existing 71x5/69x3 geometry unchanged.'}
    path=root/'config/dnf_audio_map.json'
    text=path.read_text(encoding='utf-8-sig')
    replace=api['ImportChrAttributesTool'].replace_field
    for ident,event in events.items():text=replace(text,['events'],ident,event)
    outputs={root/'config/buff_cast_ui.json':json.dumps(data,ensure_ascii=False,indent=2)+'\n',
        root/'config/enemy_health_ui.json':json.dumps(health,ensure_ascii=False,indent=2)+'\n',path:text}
    if args.write:
        dest.mkdir(parents=True,exist_ok=True)
        for pack in packs:
            target=dest/pack.name
            if target.exists() and hashlib.sha256(target.read_bytes()).digest()!=hashlib.sha256(pack.read_bytes()).digest():raise ValueError('拒绝覆盖不同源包 '+str(target))
            if not target.exists():shutil.copy2(pack,target)
        for path,text in outputs.items():
            b=text.encode('utf8')
            if path.exists() and path.read_bytes().startswith(b'\xef\xbb\xbf'):b=b'\xef\xbb\xbf'+b
            if not path.exists() or path.read_bytes()!=b:path.write_bytes(b)
    print('BUFF CAST UI 52x4 + 50x2 + 59x9 + 1x4; 4 native sounds (casting/completion separated); write=',args.write)
