"""女枪手四转职。CHR 索引用当前客户端顺序；无公开状态脚本的招式按 OBJ/ANI 作二维工程映射。"""
from pathlib import Path
import posixpath
from import_job_commands import apply_command

PO = "passiveobject/character/gunner/"
EX = "passiveobject/script_sqr_nut_qq506807329/atgunner/"
FX = "character/gunner/effect/animation/"
BOT = "monster/gunner/robot/"
# 同姿势的不同技能用独立别名，避免覆盖基础攻击、技能、枪焰与命中账本。
JOBS = {
    1: dict(atgunner_suppressingfire=[115,116,117], atgunner_killpoint=[121,122],
            atgunner_chaindevider=[118,119,120], atgunner_bloodnchain=[124],
            headshot=[41], bulletguard=[16], countershoot=[49,50], chainsnatch=[88,89],
            airraid=[46], turningshoot=[41], revolvercriticaldamageup=["buff"],
            randomshoot=["randomshoot_"+str(i) for i in range(1,5)], walkshoot=[25,28,31],
            multiheadshot=list(range(40,46)), doublegunhawk=[51,52], airraidex=[94],
            multiheadshotex=[97,98], twingunblade=[66,68,69,70,71,91,92,93]),
    2: dict(atgunner_plasmaboost=[103,104,105], atgunner_fsc_7=[106], atgunner_pt_15=[110,107],
            atgunner_operationraze=[111,112,114,113], steyrheavyrifle=[17,18], cannonball=[17,18],
            laserrifle=[17,18], flamethrowerboost=[19,20], subweaponstuckdown=["buff"],
            fm31=[19,20], stinger=[21,22], uraniumbomb=["command1","command2"], extruder=[37,38,39],
            blizzardthrowerboost=[19,20], ancienttrigger=[64,65], stingerex=[21,22]),
    3: dict(atgunner_hs12=[133,134], atgunner_g4=[137,138], atgunner_gspfalcon=[137,138],
            atgunner_magneticfield=[135,136], atgunner_mecabolt=[139], g1=[34], robotics=["buff"],
            robotsexplosion=["command1","command2"], g2=[34], robotexs=[34], robotexsex=[34], g3=[34],
            camouflage=["buff"], robottempester=[34], mechadrop=["command1","command2"],
            sparrowfactory=[34], g0=[62,63], robotez8=[34], robotez8ex=[34]),
    4: dict(atovercharge=[140], atgunner_pistolcarbine=[127,128,129], atgunner_dday=[125],
            grenadelight=["throw1","throw2"], grenadewater=["throw1","throw2"], nielsniping=[40,41],
            atgunner_gravitygrenade=[125], atgunner_g96thermobaricgranade=[125], atgunner_openfire=[126],
            freezebullet=[36], flashmine=[34], crossshoot=[35], flamebullet=[36], armorbullet=[36],
            chargebuster=[100,101], c4remote=[47,48], napalmbomb=[17,18], empstorm=["command1","command2"],
            flashmineex=[34], c4remoteex=[47,96]),
    0: dict(atdustshoot=[150,149]),  # 公共技能复用离体对象和音频管线，不改变四转职独占招式范围。
}
MELEE = {46:5,50:7,48:6,68:10,69:11,70:12,71:13,88:18,89:19,91:20,92:20,93:21,
         94:22,97:24,98:25,116:26,117:27,118:28,119:29,120:30,124:33,150:34}
VOICES = dict(turningshoot="R_FG_HSHOT", airraid="FG_AIRRAID", airraidex="R_FG_SONIC_SPIKE",
              revolvercriticaldamageup="R_FG_DB_REVOLVER", walkshoot="R_FG_MVSHOT",
              doublegunhawk="FG_DGUNHAWK_FIRST", steyrheavyrifle="FG_STEYR", cannonball="FG_CANNONBALL_GET",
              laserrifle="R_FG_LSHOT", flamethrowerboost="FG_FGUN", stinger="FG_LANCER", stingerex="FG_LANCER",
              uraniumbomb="R_FG_BIGBOMB", atgunner_g4="FG_G4", atgunner_magneticfield="FG_LSHOT_03",
              atgunner_mecabolt="FG_BOLT_MX", g1="FG_G1", g2="FG_G2", g3="FG_G3", robotics="FG_ROBOTICS",
              robotsexplosion="FG_ROBOTFIRE", robotexs="FG_VIPER", robotexsex="FG_VIPER", camouflage="FG_KAMO",
              sparrowfactory="FG_SPARROW_FACTORY", atgunner_dday="FG_D_DAY", grenadelight="FG_FLASHER_READY",
              grenadewater="FG_FREEZER_READY", atgunner_gravitygrenade="FG_GRENADE",
              atgunner_g96thermobaricgranade="FG_THERMOBARIC", flashmine="FG_FLASHMINE", flashmineex="FG_FLASHMINE",
              armorbullet="FG_METALJACKET", empstorm="FG_EMPSTORM")
BUFFS = {"revolvercriticaldamageup","robotics","camouflage","subweaponstuckdown","atovercharge",
         "freezebullet","flamebullet","armorbullet"}
# 使用现有预览的逐帧台词、枪焰和接触特效，保证重复导入不再向自己追加。
LEGACY = {"headshot","randomshoot","multiheadshot","multiheadshotex","nielsniping"}


def import_jobs(archive, read, tree, skills, timeline, clips, bindings, report, issues, sounds,
                import_body, bind_attack, sound, frames, attached, tracks, attack):
    def data(path):
        result = {}
        for tag, values in archive.sections(read(path), "cp950"):
            if tag in ("pvp","death tower","warroom"):
                break
            if values:
                result.setdefault(tag, values)
        return result

    char = data("character/gunner/atgunner.chr")
    extra = data(EX+"qq506807329new_atgunner_24376.obj")["etc attack info"]
    for script in ("setcustomdata", "setstate", "onendcurrentani", "procappend"):
        read("sqr/common_object/share_obj/atgunner/"+script+".nut")
    for job, plan in JOBS.items():
        expected = {Path(k).stem for k, v in tree["skills"].items()
                    if v["professions"] == [job] and skills[k]["type"] == "[active]"}
        if job == 0:
            shared = tree["skills"]["skill/atgunner/atdustshoot.skl"]["professions"]
            if shared != list(range(6)):
                raise ValueError("烟尘弹公共归属改变")
        elif expected != plan.keys():
            raise ValueError("女枪技能树范围变化 " + str(expected ^ plan.keys()))
        for slug, indices in plan.items():
            key = "skill/atgunner/"+slug+".skl"
            entry, source = skills[key], data(key)
            short = slug.removeprefix("atgunner_")
            for path in archive.index:
                if path.startswith("sqr/character/atgunner/") and path.endswith("/"+short+".nut"):
                    read(path)
            def motion(i):
                return Path(char["etc motion"][i]).stem.lower() if isinstance(i,int) else i
            names = [motion(i) for i in indices]
            phases = [n if slug in LEGACY else "job_"+slug+"_"+n for n in names]
            previous = timeline["skills"].get(key, {}) if slug in LEGACY else {}
            levels = source.get("level info",[0])
            native = dict(animations={}, objects={}, static_data=source.get("static data", []),
                          level_one=levels[1:1+int(levels[0])], frame_audio={})
            for field in ("suppress_body_audio","frame_audio","contact_animations"):
                if field in previous:
                    native[field] = previous[field]
            # 借用多重爆头姿势的招式只屏蔽原身体音，不能连各自独立的台词一起屏蔽。
            native.pop("suppress_body_audio", None)
            for i, name, alias in zip(indices,names,phases):
                path = import_body(alias, name)
                clip = clips[alias]
                if slug in ("turningshoot","headshot","multiheadshot","multiheadshotex","nielsniping"):
                    for frame, events in list(clip.get("sounds",{}).items()):
                        clip["sounds"][frame] = [v for v in events if not v.startswith(("R_FG_","FG_"))]
                layers = previous.get("animations",{}).get(alias)
                native["animations"][alias] = layers if layers is not None else attached(path)
                atk = MELEE.get(i, 9 if slug == "randomshoot" else None)
                if atk is not None:
                    bindings[alias] = "character/gunner/"+char["etc attack info"][atk].lower()
                    bind_attack(bindings[alias])
                if i == 116 or slug == "randomshoot" or i == 92:
                    clip["hit_resets"] = {str(j):True for j in range(1,clip["count"]) if clip["attack_box"].get(str(j))}
            def cue(index, ident, frame=0):
                if sound(ident):
                    native["frame_audio"].setdefault(phases[index],[]).append(dict(id=ident,frame=frame))
            if slug in VOICES:
                cue(0,VOICES[slug])
            def body_fx(i, fx, ms=0):
                native["animations"][phases[i]].extend(tracks(FX+fx+".ani",ms))
            def duration(i, ms):
                clip = clips[phases[i]]
                delays = clip.get("playback_delay",clip["delay"])
                clip["playback_delay"] = [max(1,round(x*ms/sum(delays))) for x in delays]
            def object_at(i, ani, atk, ms=0, x=0, life=None, step=None, speed=0, target=False, z=0, **attrs):
                # 坐标为二维行走带工程投影。飞行物沿水平方向，定点爆破锁施放瞬间目标。
                obj = attack(ani,ms) if atk else dict(source_ani=ani,start_ms=ms,frames=[],tracks=tracks(ani),independent=True)
                if atk:
                    bind_attack(atk)
                    obj["attacks"] = [dict(source=atk)]
                obj.update(offset_x=x, offset_z=z, target=target, ground_anchored=True, **attrs)
                if life:
                    obj["life_ms"] = life
                if step:
                    obj["hit_interval_ms"] = step
                if speed:
                    obj["motion_velocity"] = [speed,0]
                native["objects"].setdefault(phases[i],[]).append(obj)
                return obj
            def event(obj, ident, ms=0):
                if sound(ident):
                    obj.setdefault("object_audio",[]).append(dict(id=ident,time_ms=ms))
            def get_paths(name):
                src = data(PO+name+".obj")
                def paths(a,b):
                    return [posixpath.normpath(PO+s.lower()) for s in src.get(a,[])+src.get(b,[])]
                return paths("basic motion","etc motion"),paths("attack info","etc attack info")
            def po(i, name, frame=0, atk=0, *args, **kwargs):
                paths, atks = get_paths(name)
                return object_at(i,paths[frame],atks[atk] if atk is not None else None,*args,**kwargs)
            def ex(i, filename, idx, *args, **kwargs):
                return object_at(i,EX+"animation/"+filename+".ani",EX+extra[idx].lower() if idx is not None else None,*args,**kwargs)
            def add(obj,*paths):
                for path in paths:
                    obj["tracks"].extend(tracks(path))
            def layers(obj,name,*slots):
                files,_ = get_paths(name)
                add(obj,*(files[j] for j in slots))
            def bullet(i, ms, slot=0, atk=None, **opts):
                files, atks = get_paths("upbulletrevolver")
                return object_at(i,files[slot],atk or atks[0],ms,x=42,life=480,speed=1400,z=65,**opts)
            if slug == "atdustshoot":
                # 131/1 主判定与 131/0 曳光分开。六次脉冲复用 22002 管线的攻击参数，避免双计伤害。
                script = read("sqr/character/atgunner/atdustshoot/atdustshoot.nut")
                dispatch = read("sqr/common_object/share_obj/atgunner/setcustomdata.nut")
                read("sqr/common_object/share_obj/atgunner/else.nut")
                read("character/gunner/particle/dustshoot.ptl")
                read(PO+"downbulletrevolver.obj")
                if b"24376, 0, 165" not in script or b"sq_GetCustomAttackInfo(obj, 39)" not in dispatch:
                    raise ValueError("烟尘弹对象编号或攻击索引改变")
                folder = "passiveobject/new_character/gunner/animation/dustshoot/"
                box = folder+"dummyattackbox.ani"
                count = int(native["static_data"][10])
                life = sum(f["delay"] for f in frames(box)) - 60
                fire = clips[phases[1]]
                flags = [j for j,f in enumerate(frames(fire["pvf_path"])) if 10001 in f["flags"]]
                if 2*len(flags) != count or int(native["static_data"][11]) != 100:
                    raise ValueError("烟尘弹射击次数或范围改变")
                object_at(1,box,EX+extra[39].lower(),x=165,life=life,step=life/count,
                          max_pulses=count,damage_multipliers=[native["level_one"][0]/100.0])
                # 投影到二维平面，按 FLAG 成对出弹，固定两条散射轨迹；弹痕不参与攻击。
                for j in flags:
                    ms = sum(fire["delay"][:j])
                    for dx in (95,145):
                        obj = object_at(1,folder+"dustshot_projectile_trs.ani",None,ms,130,100,z=60)
                        obj["motion_velocity"] = [dx*10,600]
                        object_at(1,folder+"dustshot_tan_mark.ani",None,ms+100,130+dx,400)
                native["dust_flags"] = flags
                native["evidence"] = "普通分支。24376/131、ATK 39、FLAG 10001；弹道及地面脉冲为工程映射"
            elif slug in ("headshot","turningshoot"):
                bullet(0,70)
                if slug == "turningshoot":
                    body_fx(0,"headshotup")
            elif slug == "twingunblade":
                # 神迹新生道场双枪极舞刃按一次自动打到 20 Hit。将原刀刃、乱射及终结段按实测窗口编排。
                for i,(suffix,count,ms) in enumerate((("start",3,155),("attackknife1-",5,175),
                        ("attackknife2-",5,175),("attackknife3-",3,240),("attackknife4-",3,220),
                        ("finishstart",2,115),("finishrapid",5,290),("finishfinal",5,540))):
                    duration(i,ms)
                    for j in range(1,count+1):
                        body_fx(i,"attwingunblade/"+suffix+str(j))
                for i,events in ((1,[1,2]),(2,[1,2]),(3,[3,6]),(4,[1,3])):
                    clips[phases[i]]["hit_resets"] = {str(frame):True for frame in events}
                body_fx(7,"attwingunblade/finishfinaleffect")
                for alias in phases:
                    ms = sum(clips[alias]["playback_delay"])
                    for layer in native["animations"][alias]:
                        scale = ms / sum(f["delay"] for f in layer["frames"])
                        for f in layer["frames"]:
                            f["delay"] = max(1,round(f["delay"]*scale))
            elif slug == "countershoot":
                body_fx(0,"countershoot/hand")
                body_fx(1,"countershoot/shoot")
            elif slug == "bulletguard":
                body_fx(0,"bulletguardat")
            elif slug == "chainsnatch":
                body_fx(0,"atchainsnatch/chainsnatch_ablade")
                body_fx(0,"atchainsnatch/chainsnatch_awhirl")
                body_fx(1,"atchainsnatch/chainsnatch_bblade")
                body_fx(1,"atchainsnatch/chainsnatch_beffect1")
            elif slug == "airraid":
                body_fx(0,"atairraid")
                body_fx(0,"atairraiddust")
            elif slug == "walkshoot":
                for i in (1,2):
                    bullet(i,0)
                native["repeat"] = dict(first=1,last=2,count=5)
            elif slug == "multiheadshot":
                for i in range(1,5):
                    bullet(i,60)
            elif slug == "doublegunhawk":
                # 三次抛接在按下一次技能后自动衔接；轨迹拆成往返两段。
                duration(0,850)
                for i in range(2):
                    obj = object_at(i,PO+f"animation/doublegunhawk/spin{i+1}-1.ani",get_paths(slug)[1][0],
                                    120 if not i else 0, 36 if not i else 316,700,100,400 if not i else -400,z=58)
                    obj["frames"] *= 3
                native["repeat"] = dict(first=0,last=1,count=3)
            elif slug == "atgunner_killpoint":
                bullet(0,300,18,"character/gunner/"+char["etc attack info"][31].lower())
                for j in range(4):
                    bullet(1,320+j*330,0,"character/gunner/"+char["etc attack info"][31+(j==3)].lower())
            elif slug == "atgunner_bloodnchain":
                ex(0,"atbloodnchain/endhit_30",17,2770,target=True)
            elif slug == "atgunner_suppressingfire":
                native["repeat"] = dict(first=1,last=1,count=2)
            elif slug in ("steyrheavyrifle","laserrifle","fm31","flamethrowerboost","blizzardthrowerboost","stinger","stingerex"):
                folder = {"laserrifle":"laserrifleeffect","stingerex":"stinger"}.get(slug,slug)
                for j,n in enumerate(names):
                    for layer in "ab":
                        body_fx(j,"subweapon/"+folder+"/at"+n[9:]+layer)
                if slug == "steyrheavyrifle":
                    po(1,"subweaponbulletsteyr",speed=1200,x=56,z=64,life=540)
                    po(1,"atsteyrfireexplosion",ms=280,target=True,z=60)
                elif slug == "laserrifle":
                    beam = po(1,"subweaponbulletlaser",1,x=70,z=64)
                    layers(beam,"subweaponbulletlaser",2,3)
                    cue(1,"FG_LSHOT_SHOT")
                elif slug == "fm31":
                    duration(1,990)
                    for j in range(5):
                        po(1,"subweaponbulletfm31",ms=j*180,speed=880,x=56,z=60)
                        po(1,"fm-31explosion",ms=j*180+220,target=True,z=45)
                elif slug.startswith("stinger"):
                    po(1,"at"+slug,atk=None,life=470,z=98,speed=510)
                    for j in range(6):
                        hit = po(1,"atstingersub"+("ex" if slug.endswith("ex") else ""),3,0,460+100*j,
                                 (j%3-1)*38,target=True)
                        layers(hit,"atstingersub"+("ex" if slug.endswith("ex") else ""),2)
                else:
                    duration(1,1800)
                    body_fx(1,"subweapon/"+slug+"/atfire_start")
                    for j in range(6):
                        body_fx(1,"subweapon/"+slug+"/atfire_loop",150+j*240)
                        po(1,"subweaponbullet"+slug+"at",ms=100+j*240,x=62,z=58,speed=360)
                    body_fx(1,"subweapon/"+slug+"/atfire_end",1500)
            elif slug == "cannonball":
                body_fx(0,"cannonball/charge1")
                body_fx(1,"cannonball/shoot1")
                cue(1,"FG_CANNONBALL_FIRE")
                po(1,"cannonball",x=56,z=62,speed=850)
                po(1,"cannonballexplosion",ms=270,target=True,z=55)
            elif slug == "uraniumbomb":
                po(1,slug,target=True,life=450,z=210)
                blast = po(1,slug,2,1,450,target=True)
                layers(blast,slug,1,3,4,5)
            elif slug == "extruder":
                for j,n in enumerate(("bodyready1","bodycharge","bodyshoot1")):
                    body_fx(j,"extruder/"+n)
                ball = po(2,slug,1,x=64,z=60,speed=450,step=140)
                layers(ball,slug,2,3,4,5)
                hit = po(2,slug,15,1,620,target=True,z=60)
                layers(hit,slug,16,17,18,19)
            elif slug == "ancienttrigger":
                # 近身靶在 HitMain 起点以内。用同一 OBJ 的 HitMain2/ATK4，不叠加远端盒。
                # 工程时间轴：展开、16 次副炮、持续主炮、回收。保留炮身末帧，不循环出土音效。
                hold, sub_count = native["static_data"][:2]
                fire = 3460
                duration(1,fire+hold+480)
                appear = po(1,slug,life=fire+hold)
                layers(appear,slug,3,4,5,6,7,28)
                for track in appear["tracks"]:
                    if "/ancienttrigger/body" in track["ani"]:
                        track["frames"][-1]["delay"] += fire+hold-1580
                for j in range(sub_count):
                    shot = po(1,slug,1,1,1560+j*115)
                    layers(shot,slug,41,43,44)
                main = po(1,slug,98,4,fire,life=hold,step=200)
                main["frames"][0]["delay"] = hold
                layers(main,slug,53,54,55,57,66)
                for track in main["tracks"]:
                    if Path(track["ani"]).stem in ("mainmuzzle","mainelectric"):
                        track["loop"] = True
                for x in range(230,940,100):
                    for slot in (58,59) if x<930 else (60,61):
                        for track in tracks(get_paths(slug)[0][slot]):
                            track.update(offset=[x,-80],loop=True)
                            main["tracks"].append(track)
                end = po(1,slug,99,6,fire+hold)
                end["life_ms"] = 840
                add(end,*(PO+"animation/ancienttrigger/disappear%d.ani"%i for i in range(1,5)))
            elif slug == "atgunner_plasmaboost":
                ex(1,"plasmaboost/plasmaboostlaserloop_00",0,x=65,z=57,step=100)
                native["repeat"] = dict(first=1,last=1,count=3)
            elif slug == "atgunner_fsc_7":
                ex(0,"atfsc7/fscbullet_00",1,450,x=60,speed=920,z=64)
                ex(0,"atfsc7/fscfinish_25",2,820,target=True,z=60)
            elif slug == "atgunner_pt_15":
                ex(1,"pt15/pt-15_att_eff3",4,310,x=55,z=58)
                ex(1,"pt15/pt-15_explosion_glow",6,510,target=True,z=58)
            elif slug == "atgunner_operationraze":
                ex(0,"atoperationraze/startbottom_01",16)
                cue(2,"FG_OPERATION_RAZE_02")
                for j,s in enumerate(("attack1box","workoperationattack2_01","workoperationattack3_01","attack4box")):
                    ex(2,"atoperationraze/"+s,11+j,120*j,step=100)
                native["repeat"] = dict(first=2,last=2,count=3)
                ex(3,"atoperationraze/orboom02_15",8,target=True)
                duration(3,1190)
            elif slug in ("robotics","revolvercriticaldamageup","subweaponstuckdown"):
                body_fx(0,slug)
            elif slug in ("g1","g2","g3"):
                if slug == "g1":
                    unit = po(0,"g1",atk=None,x=18,z=105,life=3500)
                    layers(unit,"g1",1,2)
                    for track in unit["tracks"][:2]:
                        track["loop"] = True
                    for j in range(6):
                        po(0,"g1bullet",ms=200+j*500,x=48,z=74,speed=1200)
                        po(0,"g1bullet",1,1,370+j*500,target=True,z=52)
                if slug == "g2":
                    for j in range(3):
                        unit = po(0,"g2",4,1,230*j,x=48,z=50+20*j)
                        layers(unit,"g2",5,8)
                if slug == "g3":
                    unit = po(0,"g3",1,0,150,target=True,z=67,step=240,life=2400)
                    layers(unit,"g3",2,3,4)
                    unit["frames"][0]["delay"] = unit["life_ms"]
                    for track in unit["tracks"]:
                        track["loop"] = True
            elif slug == "robotsexplosion":
                for j in range(1,4):
                    body_fx(1,"robotsexplosion"+str(j))
            elif slug in ("robotez8","robotez8ex","robotexs","robotexsex","robottempester"):
                bot = slug[5:] + ("at" if slug == "robottempester" else "")
                mob = data(BOT+bot+".mob")
                air = bot == "tempesterat"
                bomb = bot.startswith("ez8")
                life = 1600 if bomb else 3500
                object_at(0,BOT+mob["waiting motion"][0].lower(),None,x=52,z=76 if air else 0,life=life,
                          machine=True)
                for track in native["objects"][phases[0]][-1]["tracks"]:
                    track["loop"] = True
                if bomb:
                    po(0,"ez8explosion",ms=life,x=52,detonation=True)
                    if bot == "ez8ex":
                        for j in range(3):
                            po(0,"rx78explosion",ms=life+220+130*j,x=95+j*44)
                else:
                    for j in range(7):
                        po(0,"tempestergunbullet" if air else "exsviperbullet",int(air),0,
                           270+j*420,x=72,speed=1150,z=66 if air else 35,machine_shot=True)
                    if bot == "exsex":
                        po(0,"exslaser",1,0,2500,x=80,z=40,machine_shot=True)
                    po(0,"tempesterexplosion" if air else "exsexplosion",ms=life,x=52,detonation=True)
            elif slug == "mechadrop":
                for j in range(6):
                    po(1,slug,0,None,190*j,(j%3-1)*78,target=True,z=155,life=440)
                    po(1,"mechadropexplosion",ms=430+190*j,x=(j%3-1)*78,target=True)
            elif slug == "sparrowfactory":
                unit = po(0,slug,0,None,x=54,life=3700,machine=True)
                layers(unit,slug,1,2,3,4,5)
                for j in range(10):
                    po(0,"sparrowbullet",ms=730+j*250,target=True,z=58,machine_shot=True)
                po(0,slug,6,0,3700,x=54,detonation=True)
            elif slug == "g0":
                # 道场观测先锁定再变形。自动锁定最近的前方目标，按 SKL 读等待时间和首轮机枪数。
                lock = native["static_data"][0]
                duration(1,lock)
                for name in ("lockon1","lockon2"):
                    body_fx(1,"g0/"+name)
                cursor = object_at(1,FX+"g0/lockoncursor1.ani",None,430,target=True,z=57,life=lock-430)
                add(cursor,FX+"g0/lockoncursor2.ani")
                setup = po(1,slug,5,None,lock,x=-95,life=2180)
                layers(setup,slug,6,7,8,9)
                fire = lock+1920
                core = po(1,slug,1,None,fire,x=-95,life=3870)
                layers(core,slug,2,3,4)
                for track in core["tracks"]:
                    track["loop"] = True
                for slot,at in [(10,0),(11,0),(12,0),(13,0),(14,0),(15,0),(16,0),
                                (30,300),(30,900),(38,1540),(44,1840),(50,2360),(51,2640),(53,2820)]:
                    core["tracks"].extend(tracks(get_paths(slug)[0][slot],at))
                for j in range(native["level_one"][7]):
                    po(1,"g0",ms=fire+300+j*100,target=True,z=58)
                for j in range(5):
                    po(1,"g0missile",2,0,fire+1550+190*j,target=True,z=70)
                for j in range(3):
                    beam = po(1,"g0laser",ms=fire+3020+240*j,target=True)
                    layers(beam,"g0laser",1,2,3,4)
                po(1,slug,68,None,fire+3870,x=-95,life=200)
            elif slug == "atgunner_hs12":
                ex(1,"aths-12/hs-12burst02_00",25,290,target=True)
            elif slug == "atgunner_g4":
                ex(1,"g4/start/start_body",None,life=1170,z=90)
                for j in range(8):
                    ex(1,"g4/g4",30,360+200*j,target=True,z=48)
                hit = ex(1,"g4/g4boom",31,1960,target=True,z=48,life=1150)
                add(hit,EX+"animation/g4/end/end_fire.ani")
            elif slug == "atgunner_gspfalcon":
                ex(1,"atg5falcon/corona/coronaattackexplosion_04",29,250,target=True)
            elif slug == "atgunner_magneticfield":
                ex(1,"atmagneticfield/fieldstartmiddle_01",None,life=580,target=True)
                for j in range(3):
                    ex(1,"atmagneticfield/fieldloopmiddle_04",26,540+j*960,step=160,target=True)
            elif slug == "atgunner_mecabolt":
                ex(0,"atmecabolt/land/land_mx",None,320,target=True,life=1200)
                ex(0,"atmecabolt/attack01/missileshot_mx",None,1270,target=True,life=1000)
                for j in range(4):
                    ex(0,"atmecabolt/attack01/missile_normal",36,1370+j*170,target=True,z=48)
                ex(0,"atmecabolt/attack02/rifle01_mx",None,2050,target=True,life=800)
                ex(0,"atmecabolt/attack03/attack03all_mxready",33,2700,target=True,step=235)
                ex(0,"atmecabolt/attack03/attack03finish_mxset04",34,5150,target=True)
                ex(0,"atmecabolt/attack04/boom_dodge01",35,5750,target=True)
            elif slug == "atgunner_pistolcarbine":
                for j in range(4):
                    object_at(1,PO+"animation/bulletpistolcarbine.ani",EX+extra[23].lower(),j*80,
                              x=55,z=62,speed=1600,life=380)
                native["repeat"] = dict(first=1,last=1,count=3)
            elif slug == "atgunner_dday":
                ex(0,"atdday/flare/ddayready_hg_normal",None,180,target=True,life=950)
                ex(0,"atdday/bot/ddayportal_eff_a",None,550,life=1300)
                # 原盒给出 500ms 前摇与单次脉冲，工程按道场持续轰炸窗口重复。
                area = ex(0,"atdday/ddayattackbox",24,1050,target=True,step=150)
                area["frames"][-1]["delay"] = 4500
                for j in range(14):
                    event(area,"R_D_DAY_BULLET",500+300*j)
                add(area,EX+"animation/atdday/bombbard/ddayatka_eff_a.ani",
                    EX+"animation/atdday/bombbard/ddayatkafloor_floordodge_a.ani")
                for j in range(5):
                    ex(0,"atdday/bombbard/ddaymissileatk_01",None,1740+680*j,(j%3-1)*70,life=820,target=True)
            elif slug in ("grenadelight","grenadewater"):
                po(1,slug,x=37,z=64,speed=540,life=275)
                blast = po(1,slug,5,1,320,target=True)
                layers(blast,slug,4)
            elif slug == "nielsniping":
                hit = po(1,"nielsnipinghit",ms=190,target=True,z=60)
                layers(hit,"nielsnipinghit",1)
            elif slug == "atgunner_gravitygrenade":
                for j in range(7):
                    ex(0,"grenadegravity/02_loop/grenadegravity_loop_background",18,
                       350+240*j,target=True,pull=dict(range=220,duration_ms=240,step_px=1.3))
                ex(0,"grenadegravity/03_finish/grenadegravity_finish_front",19,2030,target=True)
            elif slug == "atgunner_g96thermobaricgranade":
                ex(0,"atthermobaricgranade/granadethermobaric_granade",21,100,x=40,z=63,speed=580)
                ex(0,"atthermobaricgranade/thermobaricgranade_boomb",22,390,target=True)
            elif slug == "atgunner_openfire":
                for j in range(4):
                    ex(0,"atopenfire/atopenfireboomm1_c03",20,300+175*j,x=(j-1)*36,target=True)
            elif slug in ("flashmine","flashmineex"):
                unit = po(0,slug,0,None,x=50,life=960)
                layers(unit,slug,1,2)
                po(0,slug,6,1,930,x=50)
                po(0,"flashmineexplosion",ms=1010,x=50)
                if slug == "flashmineex":
                    po(0,"flashmineexbomb",ms=1310,x=115)
            elif slug == "crossshoot":
                body_fx(0,"crossshoot/atbody")
                shot = po(0,slug,ms=120,x=46,speed=1050,z=59)
                layers(shot,slug,1,2)
            elif slug == "chargebuster":
                for j in range(3):
                    bullet(1,75+110*j)
            elif slug in ("c4remote","c4remoteex"):
                for j in range(3 if slug.endswith("ex") else 1):
                    po(1,"c4remote",0,None,200+180*j,life=730,target=True,z=53)
                    blast = po(1,"c4remote",7,0,910+180*j,target=True,z=53)
                    layers(blast,"c4remote",8)
            elif slug == "napalmbomb":
                body_fx(1,"atnapalmbombshoot")
                po(1,"atnapalmbomb",0,None,speed=650,x=60,z=70,life=270)
                blast = po(1,"atnapalmbombexplosion",ms=310,target=True)
                layers(blast,"atnapalmbombexplosion",1)
                layers(blast,"atnapalmbomb",1,2,3,4)
            elif slug == "empstorm":
                # 原底座 ANI 末段为超长保持帧，按 SKL 持续时间停留后再播爆破。
                first = 370
                hold = int(native["static_data"][3])
                storm = po(1,slug,ms=first,target=True,life=hold+1350)
                layers(storm,slug,1,2,3,24,25,26,27,28)
                for track in storm["tracks"][:3]:
                    track["frames"][-1]["delay"] += hold
                for slot in (30,31,32,33):
                    for track in tracks(get_paths(slug)[0][slot],1460):
                        track["loop"] = True
                        storm["tracks"].append(track)
                event(storm,"EMPSTORM_READY")
                event(storm,"EMPSTORM_START",930)
                event(storm,"EMPSTORM_OPEN",1650)
                for j in range(5):
                    sub = po(1,"empstormsub",ms=first+1400+900*j,target=True,z=45)
                    layers(sub,"empstormsub",1)
                    event(sub,"R_EMPSTORM_ELEC")
                blast = po(1,"empstormexp",ms=first+hold+1350,target=True)
                layers(blast,"empstormexp",1,2,3,4,5,6,7,8,9,10)
            # setstate / procappend 的对象侧音效。触发帧按上面的二维阶段映射到对象本地时间。
            object_cues = {
                "atgunner_mecabolt": {"land_mx":"BOLT_MX_LANDING", "missileshot_mx":"BOLT_MX_SHOULDER_MISSILE",
                    "missile_normal":"BOLT_MX_SHOULDER_MISSILE_HIT","rifle01_mx":"R_BOLT_MX_RIFLE",
                    "attack03all_mxready":"BOLT_MX_LIGHT_SABER_STAB", "boom_dodge01":"BOLT_MX_EXP"},
                "atgunner_dday": {"ddayready_hg_normal":"D_DAY_READY", "ddaymissileatk_01":"R_D_DAY_SHELL"},
                "atgunner_g4": {"start_body":"G4_ROLL_START_SIGNAL"},
                "atgunner_g96thermobaricgranade": {"thermobaricgranade_boomb":"THERMOBARIC"},
                "atgunner_operationraze": {"orboom02_15":"OPERATION_RAZE_EXP"},
                "ancienttrigger": {"hitmain2":"ATRIGGER_2BEAM_SHOT"},
                "g0": {"appear1":"FG_G0_CHANGE"}
            }
            objects = [o for group in native["objects"].values() for o in group]
            for obj in objects:
                ident = object_cues.get(slug,{}).get(Path(obj["source_ani"]).stem)
                if ident:
                    event(obj,ident)
            if slug in BUFFS:
                native["buff"] = slug
            if "cool time" in source:
                entry["cooldown"] = source["cool time"][0]/1000.0
            if "consume MP" in source:
                entry["mp_cost"] = source["consume MP"][0]
            apply_command(entry,source.get("command"))
            entry.update(animation=phases, native_job=job, effect=dict(native_timeline="res://main/player/Gunner_female/native_skill_effects.json"))
            timeline["skills"][key] = native
            sources = [obj["source_ani"] for arr in native["objects"].values() for obj in arr]
            visual = [v for group in native["animations"].values() for v in group]
            visual.extend(tr for obj in objects for tr in obj["tracks"])
            events = {ident for n in phases for frame in clips[n].get("sounds",{}).values() for ident in frame}
            events.update(ident for tr in visual for frame in tr["frames"] for ident in frame.get("sounds",[]))
            events.update(e["id"] for group in native["frame_audio"].values() for e in group)
            events.update(e["id"] for obj in objects for e in obj.get("object_audio",[]))
            channels = {e["channel"] for ident in events for e in sounds["events"].get(ident,[]) if e.get("file")}
            if "voice" not in channels:
                native["missing_cast_voice"] = True
                issues.add("未找到独立施放人声:" + slug)
            report[key] = dict(job=job, motions=indices, objects=sources, buff=slug in BUFFS,
                               tracks=len(visual), audio=sorted(events), channels=sorted(channels))
            print(slug,entry["name"],len(phases),len(sources))
