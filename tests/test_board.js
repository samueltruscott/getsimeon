// Board interactions and request payloads, with the local app replaced by a fake transport.
const assert = require('node:assert/strict');
const fs = require('node:fs');
const html = fs.readFileSync(require('node:path').join(__dirname, '..', 'Simeon.html'), 'utf8');
const js = html.match(/<script>\n([\s\S]*)<\/script>/)[1];
const listeners = {}, timers = [], els = {};
const el = () => ({ value:'', textContent:'', innerHTML:'', style:{}, dataset:{},
  classList:Object.assign(new Set(),{add(c){Set.prototype.add.call(this,c)},remove(c){this.delete(c)},toggle(){},contains(c){return this.has(c)}}), getAttribute:()=> 'Delete this chat', setAttribute(){},
  addEventListener(k,f){this[k]=f;}, removeEventListener(){}, contains:()=>false,
  insertAdjacentHTML(){}, remove(){}, querySelector:()=>null, querySelectorAll:()=>[], appendChild(){} });
const requests = [];
const env = {
 localStorage:{getItem:()=>null,setItem(){},removeItem(){}},
 document:{body:el(),getElementById:id=>els[id] ||= el(),querySelector:()=>null,querySelectorAll:()=>[],
   addEventListener(k,f){(listeners[k] ||= []).push(f);},removeEventListener(k,f){listeners[k]=(listeners[k]||[]).filter(x=>x!==f);},createElement:el},
 window:{scrollTo(){},addEventListener(){},postMessage(){}}, location:{protocol:'file:',href:'file:///test'},
 navigator:{userAgent:'Chrome'},setTimeout:f=>{timers.push(f);return timers.length;},clearTimeout(){},setInterval:()=>0,
 fetch:async (url,opts)=>{ requests.push(JSON.parse(opts.body));return {ok:true,json:async()=>({answer:'I can see the picture.'})};},
 console, confirm:()=>false, AudioContext:function(){}, Blob:function(){}, URL:{}, FileReader:function(){}
};
const A = new Function(...Object.keys(env), js + `
 bdPaintBox=()=>{}; chatRefresh=()=>{}; bdRepaint=()=>{}; bdSpot=()=>({x:0,y:0}); bdMeasure=()=>{}; bdShow=()=>{};
 return {BD,CHAT,ASK,CS,C,bdChats,bdAsk,bdConfirmDelete,bdBox,chatAddFiles,chatUnfile,chatFilesHTML,refToggle,
 select(){S.course=DATA.courses[0].id;}, flush(){return new Promise(r=>queueMicrotask(r));}};
`)(...Object.values(env));
(async()=>{
 A.select(); Object.assign(A.ASK,{up:true,chat:true,files:true,reference:true}); A.C().library=true;
 els.bdQ=el(); els.bdQ.value='Explain this picture';
 const chats=A.bdChats(); chats.length=0;
 chats.push({id:'keep',t:[{q:'Keep me',a:'Answer'}]});
 const button=el(); A.bdConfirmDelete(button,'keep');
 assert.equal(chats.length,1); assert.ok(button.classList.contains('arm'),'the first click opens the bin');
 listeners.pointerdown.forEach(f=>f({target:el()}));
 assert.ok(!button.classList.contains('arm'),'clicking away shuts it');
 A.bdConfirmDelete(button,'keep'); timers.at(-1)(); assert.equal(chats.length,1);
 A.bdConfirmDelete(button,'keep'); A.bdConfirmDelete(button,'keep'); assert.equal(chats.length,0);
 A.BD.files.push({id:'image',name:'diagram.png',from:'image',parts:[{kind:'image',name:'diagram.png',data:'aGVsbG8='}]});
 A.CHAT.files.push({id:'corner',name:'corner.txt',from:'text',parts:[]});
 assert.match(A.chatFilesHTML(true),/chPreview/);
 A.refToggle();
 const box=A.bdBox(); assert.match(box,/class="chAdd"/); assert.doesNotMatch(box,/bdRef/); assert.match(box,/aria-pressed="true"/);
 A.bdAsk();
 await new Promise(r=>setImmediate(r));
 assert.equal(requests.length,1); assert.equal(requests[0].files[0].data,'aGVsbG8=');
 assert.equal(requests[0].reference,true); assert.equal(chats[0].t[0].a,'I can see the picture.');
 assert.deepEqual(chats[0].t[0].files,[{name:'diagram.png',kind:'image'}]);
 assert.ok(!JSON.stringify(A.CS()).includes('aGVsbG8='));
 assert.equal(A.BD.files.length,0); assert.equal(A.CHAT.files.length,1); assert.equal(Object.keys(A.CHAT.out).length,0);
 A.BD.files.push({id:'busy',busy:true,parts:[]}); els.bdQ.value='Wait for the file'; A.bdAsk();
 assert.equal(requests.length,1); assert.equal(els.bdQ.value,'Wait for the file');
 A.chatUnfile('busy',true); assert.equal(A.BD.files.length,0);
 await A.chatAddFiles(Array.from({length:5},(_,i)=>({name:`note${i}.txt`,type:'text/plain',size:3,text:async()=> 'abc'})),true);
 assert.equal(A.BD.files.length,4);
 Object.assign(A.ASK,{up:true,chat:true,files:true}); els.bdQ.value=''; A.bdAsk(); await new Promise(r=>setImmediate(r));
 assert.equal(requests.length,2); assert.equal(requests[1].files.length,4); assert.ok(requests[1].question.length>2);
 A.ASK.files=false; A.ASK.reference=false; assert.doesNotMatch(A.bdBox(),/class="chAdd"/);
 console.log('Board: deletion confirmation, cancellation, attachment limits, request data, reference toggle and saved-data privacy passed.');
})().catch(e=>{console.error(e);process.exitCode=1;});
