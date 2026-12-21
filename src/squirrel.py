# -*- coding: utf-8 -*-
"""Simeon — pixel squirrel, and his acorn."""
import json, os

_HERE = os.path.dirname(os.path.abspath(__file__))
FRAMES = json.load(open(os.path.join(_HERE, "simeon_frames.json")))
_ALL_PROPS = json.load(open(os.path.join(_HERE, "props.json")))
PROPS = {"acorn": _ALL_PROPS["acorn"]}          # tree retired
# his run cycle: five frames in a 31×19 box, from brand/sprites/simeon-run-sheet.png (src/make_run_frames.py)
RUN = json.load(open(os.path.join(_HERE, "simeon_run.json")))
# his Christmas hat, worn 1 to 31 December: src/simeon_hat.json, put on every frame by wear() below
HAT = json.load(open(os.path.join(_HERE, "simeon_hat.json")))

PALETTE = {
    "B": "#af5e2d", "D": "#8c4317", "L": "#d6af97",
    "M": "#d1a488", "E": "#363636", "K": "#000000",
    "S": "#5c3a15", "C": "#d9a05b",             # acorn
}

CSS = """
#sqLayer{position:fixed;left:0;right:0;bottom:0;height:0;z-index:14;pointer-events:none}
#sqLayer canvas{position:absolute;image-rendering:pixelated;image-rendering:crisp-edges}
#sqHit{position:absolute;padding:14px;pointer-events:auto;cursor:pointer;
  opacity:0;transition:opacity .3s}
#sqHit.vis{opacity:1}
#sqNut{opacity:0;transition:opacity .45s}
#sqNut.vis{opacity:1}
#sqBub{position:absolute;background:#fff;color:#141414;border:3px solid #141414;
  font-size:12.5px;line-height:1.45;padding:7px 11px;max-width:236px;opacity:0;
  transition:opacity .22s;pointer-events:none;
  clip-path:polygon(4px 0,calc(100% - 4px) 0,calc(100% - 4px) 4px,100% 4px,
    100% calc(100% - 4px),calc(100% - 4px) calc(100% - 4px),calc(100% - 4px) 100%,
    4px 100%,4px calc(100% - 4px),0 calc(100% - 4px),0 4px,4px 4px)}
#sqBub.on{opacity:1}
#sqBub i{display:block;position:absolute;bottom:-13px;left:16px;width:6px;height:6px;
  background:#141414;box-shadow:6px 0 0 #141414,0 6px 0 #141414,-3px 0 0 #fff,3px 3px 0 #fff}
"""

JS = r"""
/* ---------------- Simeon and his acorn ---------------- */
const SQ_FRAMES=__FRAMES__, SQ_PROPS=__PROPS__, SQ_PAL=__PALETTE__, SQ_RUN=__RUN__;
__HAT__
const PX=3, SW=26, SH=16;                       // squirrel native size (his still frames)
/* The walker and the loading screen draw him in his run's box (31×19): the run reaches higher
   and wider than he stands, and his still frames sit in it at (ox, oy), on the same feet. */
const BW=SQ_RUN.w, BH=SQ_RUN.h;
const SQ_BOXED={};
function sqBoxed(name){
  if(SQ_BOXED[name]) return SQ_BOXED[name];
  const m=/^run(\d)$/.exec(name);
  if(m) return SQ_BOXED[name]=SQ_RUN.frames[(+m[1]-1)%SQ_RUN.frames.length];
  const g=SQ_FRAMES[name]||SQ_FRAMES.idleA, out=[];
  for(let y=0;y<BH;y++){ const r=g[y-SQ_RUN.oy];
    out.push(r ? ".".repeat(SQ_RUN.ox)+r+".".repeat(Math.max(0,BW-SQ_RUN.ox-r.length)) : ".".repeat(BW)); }
  return SQ_BOXED[name]=out;
}
const sqRunFrame=n=>"run"+(1+(n%SQ_RUN.frames.length));
const NW=7, NH=8;                               // acorn
const SQ_IDLE=120000;       // stillness before he ventures out: 2 minutes (the default; Settings can change it)
const SQ_CALLED=20000;      // called with S, he stays out this long whatever the mouse does
const sqIdle=()=>{ const w=+S.sqWait; return w>0 ? w*1000 : SQ_IDLE; };
const SQ_G=0.55;            // gravity, for jumping onto the chat bar and down off it
const SQ_TICK=170;
const HIDDEN=-(BH*PX+8), PEEK=-(BH*PX*0.52), GROUND=2;
const NEAR=105;             // pointer grace radius — inside this he does NOT flee

const sq={hit:null,el:null,ctx:null,bub:null,nut:null,nutCtx:null,
  state:"gone",x:0,tx:0,y:HIDDEN,ty:HIDDEN,air:false,vy:0,dir:-1,frame:0,t:0,next:0,drawn:null,
  lastAct:Date.now(),calledUntil:0,talkUntil:0,px:-1,py:-1,watching:false,
  nutX:0,nutTo:null,nutOn:false,bats:0,goneAt:0};

/* ---- drawing ---- */
function pxDraw(ctx,grid,w,h,flip){
  ctx.clearRect(0,0,w*PX,h*PX);
  for(let r=0;r<grid.length;r++){const row=grid[r];
    for(let c=0;c<row.length;c++){
      const ch=row[c]; if(ch===".") continue;
      const col=SQ_PAL[ch]; if(!col) continue;
      ctx.fillStyle=col;
      ctx.fillRect((flip?(w-1-c):c)*PX, r*PX, PX, PX);
    }}
}
function sqDraw(name,flip){
  const k=name+(flip?"|f":""); if(sq.drawn===k) return; sq.drawn=k;
  pxDraw(sq.ctx,sqBoxed(name),BW,BH,flip);
}

/* ---- speech ---- */
function sqSay(msg,ms){
  if(!sq.bub) return;
  sq.talkUntil=Date.now()+(ms||4200);
  sq.bub.firstChild.nodeValue=msg;
  sq.bub.classList.add("on"); sqPlaceBubble();
}
function sqHush(){ if(sq.bub){sq.bub.classList.remove("on"); sq.talkUntil=0;} }
function sqPlaceBubble(){
  if(!sq.bub) return;
  const w=sq.bub.offsetWidth||190;
  sq.bub.style.left=Math.round(Math.max(8,Math.min(sq.x-8,window.innerWidth-w-8)))+"px";
  sq.bub.style.bottom=Math.round(sq.y+BH*PX+14)+"px";
}
/* What he says. Anything subject-specific comes from the course itself
   (C().lines, keyed by view plus a course-wide "general"); the lines below are
   about studying rather than the material, so every course gets them. */
/* What he says. Anything subject-specific comes from the course (C().lines):
     lines[view]        this page
     lines.topics[tag]  the question type in front of you (question page, or a
                        Practice filter set to one topic)
     lines["day"+n]     the plan day (or block) you are looking at
     lines.general      any page
   The lines below are about studying rather than the material, so every course
   gets them. Hints that match what is on screen are picked most of the time. */
function sqLine(){
  // a plan's own lines are in the plan's language: in Swedish or Dutch, only a plan built in it adds them
  const o=overall(), cd=currentDay(), L=(LANG()==="en" || C().lang===LANG()) ? (C().lines||{}) : {};
  const specific=[], p=[];

  if(L[view]) specific.push.apply(specific, L[view]);
  if(L.topics){
    let tags=[];
    if(view==="q"){ const q=byId(ctx.id); if(q) tags=q.topics; }
    else if(view==="practice" && ctx.filter) tags=[ctx.filter];
    tags.forEach(t=>{ if(L.topics[t]) specific.push.apply(specific, L.topics[t]); });
  }
  const dayKey = view==="day" ? ctx.day : (view==="dash"||view==="plan") ? cd : null;
  if(dayKey && L["day"+dayKey]) specific.push.apply(specific, L["day"+dayKey]);

  if(view==="prog") p.push(tr("Anything under 70% is where the time should go.", "Allt under 70 % är där tiden ska läggas.", "Alles onder 70% is waar de tijd heen moet."));
  if(o.d===0)         p.push(tr(unitName(cd)+" is waiting. I'll be here.", unitName(cd)+" väntar. Jag finns här.", unitName(cd)+" wacht. Ik ben hier."),
                             tr("Paper and pen ready? That's the whole point.", "Papper och penna redo? Det är hela poängen.", "Pen en papier klaar? Daar draait het om."));
  else if(o.pct>=100) p.push(tr("You've done all "+o.t+". Go and sit the mock.", "Du har gjort alla "+o.t+". Gå och skriv provtentan.", "Je hebt alle "+o.t+" gedaan. Ga het proeftentamen maken."));
  else if(o.pct>=60)  p.push(tr(o.d+" of "+o.t+" done. The hard half is behind you.", o.d+" av "+o.t+" klara. Den svåra halvan är avklarad.", o.d+" van "+o.t+" gedaan. De moeilijke helft heb je gehad."));
  else                p.push(tr(o.d+" done, "+(o.t-o.d)+" to go.", o.d+" klara, "+(o.t-o.d)+" kvar.", o.d+" gedaan, nog "+(o.t-o.d)+" te gaan."));
  if(S.pomCount>=8)   p.push(tr(S.pomCount+" focus blocks. Someone's been working.", S.pomCount+" fokuspass. Någon har jobbat.", S.pomCount+" focusblokken. Er is hier gewerkt."));

  if(L.general) p.push.apply(p, L.general);      // this course, any page

  if(SV) p.push("Att läsa svaret är inte samma sak som att skriva det.",
         "Du kan läsa om en sida hur länge som helst. Testa att stänga den i stället.",
         "Ingen minns en formel de aldrig skrev ner.",
         "Provtentan är det enda ärliga testet på om du kan det.",
         "Långsamt går bra. Att stanna gör det inte.",
         "Skriv först. Kontrollera sedan. Aldrig tvärtom.",
         "Bry dig inte om mig.");
  else if(NL) p.push("Het antwoord lezen is niet hetzelfde als het schrijven.",
         "Je kunt een pagina eindeloos herlezen. Probeer hem eens dicht te doen.",
         "Niemand onthoudt een formule die hij nooit heeft opgeschreven.",
         "Het proeftentamen is de enige eerlijke test of je het kunt.",
         "Langzaam is prima. Stoppen niet.",
         "Schrijf het eerst uit. Controleer dan. Nooit andersom.",
         "Let maar niet op mij.");
  else p.push("Reading the answer isn't the same as writing it.",
         "You can reread a page forever. Try closing it instead.",
         "Nobody remembers a formula they never wrote down.",
         "The mock is the only honest test of whether you know it.",
         "Slow is fine. Stopping isn't.",
         "Write it out. Then check. Never the other way round.",
         "Don't mind me.");

  const pool = (specific.length && Math.random() < 0.65) ? specific : specific.concat(p);
  return pool[Math.floor(Math.random()*pool.length)];
}

/* when he catches the acorn: about acorns, never a course (every student hears these) */
const CATCH_EN=["Got it.","Mine.","Saving that one for winter.",
             "One acorn. Now one question.","Filed. Back to work."];
const CATCH_SV=["Fångad.","Min.","Den sparar jag till vintern.",
             "Ett ekollon. Nu en fråga.","Undanlagd. Tillbaka till jobbet."];
const CATCH_NL=["Hebbes.","Van mij.","Die bewaar ik voor de winter.",
             "Eén eikel. Nu één vraag.","Opgeborgen. Weer aan het werk."];

/* ---- build ---- */
function sqBuild(){
  if(sq.el) return;
  const L=document.createElement("div"); L.id="sqLayer";

  const nut=document.createElement("canvas"); nut.id="sqNut";
  nut.width=NW*PX; nut.height=NH*PX;
  nut.style.width=(NW*PX)+"px"; nut.style.height=(NH*PX)+"px";
  L.appendChild(nut);

  const b=document.createElement("div"); b.id="sqBub";
  b.appendChild(document.createTextNode("")); b.appendChild(document.createElement("i"));
  b.setAttribute("aria-hidden","true"); L.appendChild(b);

  const hit=document.createElement("div"); hit.id="sqHit";
  const c=document.createElement("canvas"); c.id="sqCan";
  c.width=BW*PX; c.height=BH*PX;
  c.style.width=(BW*PX)+"px"; c.style.height=(BH*PX)+"px";
  c.style.position="static"; c.style.display="block";
  hit.appendChild(c); L.appendChild(hit);
  document.body.appendChild(L);

  sq.hit=hit; sq.el=c; sq.ctx=c.getContext("2d"); sq.bub=b;
  sq.nut=nut; sq.nutCtx=nut.getContext("2d");
  hit.setAttribute("aria-hidden","true"); hit.title="Simeon";
  pxDraw(sq.nutCtx,SQ_PROPS.acorn,NW,NH,false);

  sq.x=sq.tx=Math.round(window.innerWidth*0.62);
  hit.addEventListener("click",sqPoke);
}

/* ---- proximity: the whole point is that he tolerates you reaching for him ---- */
function sqNearPointer(){
  if(sq.px<0) return false;
  const cx=sq.x+BW*PX/2, cy=window.innerHeight-sq.y-BH*PX/2;
  return Math.abs(sq.px-cx)<NEAR && Math.abs(sq.py-cy)<NEAR;
}

function sqBusy(){
  if(S.squirrel===false) return true;
  if(pom.run) return true;
  if(gated) return true;              // boot screen / subject picker is up
  if(view==="q" && qt.run) return true;
  if(HEALTH.ok===false || SWITCHED) return true;
  if(view==="day" && ctx.day===mockDay() && CS().mock && CS().mock.start && !CS().mock.end) return true;
  return false;
}

function sqSet(st){
  if(sq.state===st) return;
  sq.state=st;
  if(st==="gone"){
    sqHush(); sq.goneAt=Date.now();
    sq.hit&&sq.hit.classList.remove("vis");
    sqNutOff();
    sq.ty=HIDDEN;
  } else {
    sq.hit&&sq.hit.classList.add("vis");
    sq.ty = (st==="peek") ? PEEK : GROUND;
  }
}

function sqPoke(ev){
  if(ev) ev.stopPropagation();
  if(sq.state==="gone") return;
  sq.lastAct=Date.now()-sqIdle()-500;      // being petted is not "working"
  sqSay(sqLine(),5200);
  sq.next=Date.now()+5400;
}

/* ---- acorn ---- */
const SQ_NUT_GAP=46;                                // how far behind a rolling acorn he keeps
function sqMaxX(){ return Math.max(10, window.innerWidth-BW*PX-10); }
function sqClampX(v){ return Math.max(10, Math.min(sqMaxX(), v)); }

/* Where the acorn can lie: where he can reach it (centred under him), never under the bar. */
function sqNutMin(){ return 10+BW*PX/2-NW*PX/2; }
function sqNutMax(){ return sqMaxX()+BW*PX/2-NW*PX/2; }
function sqNutOn(){
  sq.nutX=Math.max(sqNutMin(),Math.min(sqNutMax(), sq.x+(Math.random()<0.5?-1:1)*(140+Math.random()*260)));
  sq.nutOn=true; sq.nutTo=null; sq.bats=0; sqNutClear();
  sq.nut.style.left=Math.round(sq.nutX)+"px";
  sq.nut.style.bottom=GROUND+"px";
  sq.nut.classList.add("vis");
}
/* The chat bar, shut in its corner, is something to stand on: its span and its top,
   measured from the bottom of the window. Looked up a few times a second, not every frame. */
let sqBarAt=0, sqBarR=null;
function sqBar(){
  const now=Date.now(); if(now-sqBarAt<250) return sqBarR;
  sqBarAt=now; sqBarR=null;
  const f=document.getElementById("chatFab"), cl=document.body.classList;
  if(!f || !f.getBoundingClientRect || !cl.contains || !cl.contains("chatBar") || f.classList.contains("hide")) return null;
  const r=f.getBoundingClientRect();
  if(r.width>=120 && r.height>0) sqBarR={left:r.left, right:r.right, top:Math.round(window.innerHeight-r.top-1)};
  return sqBarR;
}
/* Where his feet go with him moved by off: on the bar while he's over it, else the floor. */
function sqFloor(off){
  const r=sqBar(); if(!r) return GROUND;
  const a=sq.x+(off||0)+14, b=sq.x+(off||0)+BW*PX-14;
  return (b>r.left+6 && a<r.right-6) ? r.top : GROUND;
}
/* The acorn stays on the floor, never under the bar. */
function sqNutClear(){
  const r=sqBar(); if(!r) return;
  if(sqNutUnder(sq.nutX)) sq.nutX=Math.max(sqNutMin(), r.left-60-NW*PX);
}
function sqNutUnder(x){ const r=sqBar(); return !!r && x+NW*PX>r.left-30 && x<r.right+10; }
function sqNutOff(){ sq.nutOn=false; if(sq.nut) sq.nut.classList.remove("vis"); }
/* He bats it on ahead, and it rolls there (never jumps, never behind him, never under the bar).
   No room ahead: he doesn't bat it, he just takes it. */
function sqBat(){
  const r=sqBar();
  let to=Math.max(sqNutMin(),Math.min(sqNutMax(), sq.nutX+sq.dir*(60+Math.random()*110)));
  if(sqNutUnder(to)) to = sq.dir>0 ? r.left-60-NW*PX : r.right+10;
  if((to-sq.nutX)*sq.dir<30 || to<sqNutMin() || to>sqNutMax()) return false;
  sq.nutTo=to; sq.bats++;
  return true;
}
function sqNutRoll(){
  if(!sq.nutOn || sq.nutTo===null) return;
  const d=sq.nutTo-sq.nutX;
  if(Math.abs(d)<0.6){ sq.nutX=sq.nutTo; sq.nutTo=null; }
  else sq.nutX+=Math.sign(d)*Math.max(0.6, Math.min(Math.abs(d)*0.09, 4.2));
  sq.nut.style.left=Math.round(sq.nutX)+"px";
}

function sqWander(){
  const max=sqMaxX();
  const t=sq.x+(Math.random()<0.5?-1:1)*(70+Math.random()*Math.min(320,max*0.4));
  sq.tx=Math.max(10,Math.min(max,t));
}

/* ---- main loop ---- */
function sqLoop(){
  const now=Date.now();
  const near=sqNearPointer();
  sq.watching = near && sq.state==="out";
  const idle=now-sq.lastAct, called=now<sq.calledUntil;

  if(sqBusy()){ sqSet("gone"); }
  else if(near && (sq.state==="run"||sq.state==="chase")){
    sqSet("out"); sq.next=now+2600;                 // you came over — he stops and looks up
  }
  else if(idle>sqIdle() || called || (near && sq.state!=="gone")){
    if(sq.state==="gone"){ sqSet("peek"); sq.next=now+2200; }
    else if(sq.state==="peek" && now>sq.next){ sqSet("out"); sq.next=now+2200+Math.random()*3000; }
    else if(sq.state==="out" && now>sq.next && !near){
      const r=Math.random();
      if(sq.nutOn){ sq.tx=sqClampX(sq.nutX-BW*PX/2+NW*PX/2); sqSet("chase"); sq.next=now+9000; }
      else if(r<0.30){ sqSay(sqLine()); sq.next=now+5200+Math.random()*4000; }
      else if(r<0.55){ sqNutOn(); sq.next=now+400; }
      else { sqWander(); sqSet("run"); sq.next=now+8000; }
    }
    else if(sq.state==="run" && (Math.abs(sq.tx-sq.x)<2 || now>sq.next)){
      sq.x=sq.tx; sqSet("out"); sq.next=now+2600+Math.random()*4200;
    }
    else if(sq.state==="chase"){
      sq.tx=sqClampX(sq.nutX-BW*PX/2+NW*PX/2);
      // still rolling: he follows a few steps behind it, never on top of it (that looked like
      // pushing it along as it slowed), and walks up once it stops
      if(sq.nutTo!==null){
        const rd=Math.sign(sq.nutTo-sq.nutX), behind=sqClampX(sq.tx-rd*SQ_NUT_GAP);
        sq.tx=(behind-sq.x)*rd>0 ? behind : sq.x;    // too close already: he waits, not backs off
      }
      if(!sq.nutOn || now>sq.next){ sqSet("out"); sq.next=now+2600; }
      else if(sq.nutTo===null && Math.abs(sq.x-sq.tx)<4){
        if(sq.bats<2 && Math.random()<0.62 && sqBat()){}
        else { sqNutOff(); const K=SV?CATCH_SV:NL?CATCH_NL:CATCH_EN; sqSay(K[Math.floor(Math.random()*K.length)],3600);
               sqSet("out"); sq.next=now+4200+Math.random()*4000; }
      }
    }
  }
  else if(sq.state!=="gone"){ sqSet("gone"); }

  sqNutRoll();
  /* horizontal movement */
  if(sq.state==="run"||sq.state==="chase"){
    const d=sq.tx-sq.x;
    if(Math.abs(d)>0.5){
      sq.dir=Math.sign(d);
      sq.x+=Math.sign(d)*Math.min(sq.state==="chase"?2.4:1.6, Math.abs(d));
    }
  }
  sq.x=sqClampX(sq.x);                              // never leave the viewport
  if(near && sq.state==="out"){
    sq.dir = (sq.px > sq.x+BW*PX/2) ? 1 : -1;       // he turns to look at the cursor
  }

  /* vertical: peeking and hiding ease up and down; out, he walks on the floor, jumps up
     onto the chat bar when he runs into it, walks along it, and drops off the end */
  if(sq.state==="gone" || sq.state==="peek" || (!sq.air && sq.y<GROUND-1)){
    sq.air=false; sq.vy=0;
    sq.y += (sq.ty-sq.y)*0.14;
  } else if(sq.air){
    sq.vy-=SQ_G; sq.y+=sq.vy;
    const f=sqFloor(0);
    if(sq.vy<0 && sq.y<=f){ sq.y=f; sq.air=false; sq.vy=0; }
  } else {
    const moving=(sq.state==="run"||sq.state==="chase");
    const here=sqFloor(0), ahead=moving ? sqFloor(sq.dir*Math.min(30, Math.abs(sq.tx-sq.x))) : here;
    if(ahead>sq.y+2){ sq.air=true; sq.vy=Math.sqrt(2*SQ_G*(ahead-sq.y+16)); }   // up he goes
    else if(here<sq.y-2){ sq.air=true; sq.vy=1.2; }                            // off the end
    else sq.y=here;
  }
  if(sq.state==="gone" && now-sq.goneAt>420) sq.y=sq.ty=HIDDEN;

  if(sq.hit){
    sq.hit.style.left=Math.round(sq.x-14)+"px";
    sq.hit.style.bottom=Math.round(sq.y-14)+"px";
  }
  if(sq.talkUntil>now) sqPlaceBubble(); else if(sq.talkUntil) sqHush();

  /* frames: the run cycle at its own pace, standing slower */
  const moving=(sq.state==="run"||sq.state==="chase");
  if(now-sq.t>(moving?SQ_RUN.ms:SQ_TICK)){
    sq.t=now; sq.frame++;
    if(sq.state!=="gone"){
      if(moving) sqDraw(sqRunFrame(sq.frame), sq.dir>0);
      else sqDraw((sq.frame%26===0)?"idleB":"idleA", sq.dir>0);
    }
  }
  requestAnimationFrame(sqLoop);
}

function sqSummon(){
  if(S.squirrel===false){ toast(tr("Simeon is retired — turn him back on under Settings.", "Simeon har gått i pension – slå på honom igen under Inställningar.", "Simeon is met pensioen — zet hem weer aan onder Instellingen.")); return; }
  sq.lastAct=Date.now()-sqIdle()-1000;
  sq.calledUntil=Date.now()+SQ_CALLED;        // nudging the mouse to look at him doesn't send him back
  if(sq.state==="gone"){ sqSet("peek"); sq.next=Date.now()+900; }
}

function sqInit(){
  sqBuild();
  document.addEventListener("mousemove",e=>{
    sq.px=e.clientX; sq.py=e.clientY;
    if(!sqNearPointer()) sq.lastAct=Date.now();       // reaching for him is not "working"
  },{passive:true});
  ["keydown","wheel","touchstart"].forEach(ev=>
    document.addEventListener(ev,()=>{ sq.lastAct=Date.now(); },{passive:true}));
  document.addEventListener("mousedown",e=>{
    if(sq.hit && sq.hit.contains(e.target)) return;   // clicking him is not "working"
    sq.lastAct=Date.now();
  },{passive:true});
  document.addEventListener("visibilitychange",()=>{ sq.lastAct=Date.now(); });
  window.addEventListener("resize",()=>{
    sq.x=sqClampX(sq.x); sq.tx=sqClampX(sq.tx);
  });
  sqLoop();
}
"""


def wear(grid):
    """One of his frames with the Christmas hat on: placed by his ear, the topmost B in the head's columns."""
    ex, ey = next((x, y) for y, row in enumerate(grid) for x, ch in enumerate(row[:12]) if ch == "B")
    dx, dy = ex - HAT["ear"][0], ey - HAT["ear"][1]
    rows = [list(r) for r in grid]
    for y, line in enumerate(HAT["hat"]):
        for x, ch in enumerate(line):
            if ch != ".":
                assert 0 <= y + dy < len(rows) and 0 <= x + dx < len(rows[0]), "the hat goes off the frame"
                rows[y + dy][x + dx] = ch
    return ["".join(r) for r in rows]


def hatted():
    """Everything a page or app needs to put the hat on: the days, its colours, and his frames wearing it."""
    md = lambda s: int(s.replace("-", ""))
    return {"from": md(HAT["from"]), "to": md(HAT["to"]), "pal": HAT["palette"],
            "frames": {k: wear(g) for k, g in FRAMES.items()}, "run": [wear(g) for g in RUN["frames"]]}


def hat_js(frames="SQ_FRAMES", pal="SQ_PAL", run="SQ_RUN", favicon=False):
    """A line of JS that, from 1 to 31 December by the computer's own calendar, swaps his frames for the
    hatted ones in place (so everything that draws him wears it), and with favicon, the tab icon too."""
    fav = ("try{const c=document.createElement('canvas');c.width=c.height=32;const g=c.getContext('2d');"
           f"{frames}.idleA.forEach((r,y)=>[...r].forEach((ch,x)=>{{const k={pal}[ch];if(k){{g.fillStyle=k;g.fillRect(3+x,8+y,1,1);}}}}));"
           "const l=document.querySelector('link[rel=icon]');if(l)l.href=c.toDataURL('image/png');}catch(e){}") if favicon else ""
    return ("/* his Christmas hat, 1 to 31 December (src/simeon_hat.json) */\n"
            "(H=>{const d=new Date(),md=(d.getMonth()+1)*100+d.getDate();if(md<H.from||md>H.to)return;"
            f"Object.assign({frames},H.frames);Object.assign({pal},H.pal);"
            + (f"if({run})H.run.forEach((g,i)=>{{{run}.frames[i]=g;}});" if run else "")
            + fav + "})(" + json.dumps(hatted(), separators=(",", ":")) + ");")


def build():
    return (JS.replace("__FRAMES__", json.dumps(FRAMES))
              .replace("__PROPS__", json.dumps(PROPS))
              .replace("__PALETTE__", json.dumps(PALETTE))
              .replace("__RUN__", json.dumps(RUN))
              .replace("__HAT__", hat_js(favicon=True)))
