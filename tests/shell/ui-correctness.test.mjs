import { expect, test } from 'bun:test';
import { readFileSync } from 'node:fs';
import { functions } from '../helpers/qml.mjs';
import * as Lay from '../../shell/modules/overview/overview.mjs';
test('proximity follows visible monitor center rather than capped host center',()=>{
 const rules=new Function(readFileSync(new URL('../../shell/services/proximity.js',import.meta.url),'utf8').replace(/^\.pragma library\s*$/m,'')+'\nreturn { inZone };')();
 const s=functions('shell/modules/island/IslandProximity.qml',['inZone'],{onThisScreen:true,localX:960,localY:25,zoneW:260,win:{width:1120,screen:{width:1920},restW:900,restH:30,top:0},Proximity:rules});
 expect(s.inZone(0)).toBe(true);s.localX=560;expect(s.inZone(0)).toBe(false);
 s.localX=1360;expect(s.inZone(20)).toBe(false);
});
test('failed package review can be retried without losing other package reviews',()=>{
 let requests=0;
 const s=functions('shell/services/Updates.qml',['review'],{reviews:{a:{error:'offline'},b:{head:'good'}},reviewing:'',reviewQueue:[],nextReview(){requests++;}});
 s.review('a');expect(requests).toBe(1);expect(s.reviews.b.head).toBe('good');
});
test('default accent chooses readable dark ink for small text',()=>{
 const src=readFileSync(new URL('../../shell/config/Theme.qml',import.meta.url),'utf8');
 const expression=src.match(/readonly property color onAccent: (.+)/)[1];
 const scope={accent:{r:10/255,g:132/255,b:1}};
 if(src.includes('function contrastInk(')) functions('shell/config/Theme.qml',['contrastInk','luminance'],scope);
 expect(new Function('s','with(s){return '+expression+'}')(scope)).toBe('#000000');
});

test('the high-contrast setting cannot hide inkFor contrast arithmetic',()=>{
 const color=(c)=>typeof c==='object'?c:{r:parseInt(c.slice(1,3),16)/255,g:parseInt(c.slice(3,5),16)/255,b:parseInt(c.slice(5,7),16)/255};
 const s=functions('shell/config/Theme.qml',['inkFor','contrastRatio','luminance'],{themeBg:'#16161d',contrast:true,Qt:{color}});
 expect(s.inkFor(['#ffffff'],'x')).toBe('#000000');
 expect(s.inkFor(['#000000'],'x')).toBe('#ffffff');
});

test('overview includes XWayland windows even when capture is unavailable',()=>{
 const t={workspace:{id:2,name:'2'},wayland:null,address:'abc',title:'xterm',monitor:{name:'DP-1'},lastIpcObject:{at:[0,0],size:[800,600]}};
 const s=functions('shell/modules/overview/Overview.qml',['recordOf','addressOf'],{Lay,specialIds:{}});
 const r=s.recordOf(t);
 expect(r.t).toBe(t);expect(r.address).toBe('0xabc');expect(r.ws).toBe(2);expect(r.mapped).toBe(true);
});

test('overview keeps special workspaces apart though Hyprland gives them no id',()=>{
 const ids=Lay.specialIds(['1','special:special','special:minimized','11']);
 const s=functions('shell/modules/overview/Overview.qml',['recordOf','addressOf'],{Lay,specialIds:ids});
 const a=s.recordOf({workspace:{id:-1,name:'special:special'},address:'0xa',lastIpcObject:{}});
 const b=s.recordOf({workspace:{id:-1,name:'special:minimized'},address:'0xb',lastIpcObject:{}});
 expect(a.ws).toBeLessThan(0);expect(b.ws).toBeLessThan(0);expect(a.ws).not.toBe(b.ws);
});

test('display preset request does not publish success before state-file acknowledgement',()=>{
 let command;
 const s=functions('shell/services/Display.qml',['setPreset'],{presets:[{id:'movie'}],choice:'everyday',auto:'',autoWhy:'',requestedPreset:'',presetError:'',run(c,done){command=c;},presetApply:{running:false},presetDeadline:{restart(){},stop(){}},presetGeneration:0});
 s.setPreset('movie');expect(s.choice).toBe('everyday');expect(s.requestedPreset).toBe('movie');
});

test('approval is not displayed before helper persistence succeeds',()=>{
 const s=functions('shell/services/Updates.qml',['approve'],{reviews:{a:{head:'sha'}},bin:'fixture',approvedSha:{},setExcluded(){},Quickshell:{execDetached(){}},enqueueMutation(){}});
 s.approve('a');expect(s.approvedSha.a).toBeUndefined();
});

test('late review from an older check cannot replace current review state',()=>{
 const s=functions('shell/services/Updates.qml',['acceptReview'],{reviewEpoch:2,reviews:{a:{head:'new'}},reviewing:'a'});
 s.acceptReview('{"head":"old"}',1);expect(s.reviews.a.head).toBe('new');
});
test('failed approval persistence keeps package unapproved and explains failure',()=>{
 const s=functions('shell/services/Updates.qml',['finishMutation'],{mutationCurrent:{op:'approve',name:'a',sha:'sha'},reviews:{a:{head:'sha'}},approvedSha:{},mutationError:''});
 s.finishMutation(1);expect(s.approvedSha.a).toBeUndefined();expect(s.mutationError.length).toBeGreaterThan(0);
});

test('new display request cancels prior readback deadline and bounds command lifetime',()=>{
 let stopped=0;
 const s=functions('shell/services/Display.qml',['setPreset'],{presets:[{id:'movie'}],requestedPreset:'',presetError:'',presetApply:{running:false},presetDeadline:{stop(){stopped++;}}});
 s.setPreset('movie');expect(stopped).toBe(1);expect(s.presetApply.command[0]).toBe('timeout');
});

test('completed power hold resets progress so the next use requires a full hold',()=>{
 let fired=0;
 const src=readFileSync(new URL('../../shell/modules/lock/HoldButton.qml',import.meta.url),'utf8');
 const s={holding:true,held:1,fired(){fired++;}};s.btn=s;
 if(src.includes('function fireHeld(')) functions('shell/modules/lock/HoldButton.qml',['fireHeld'],s);
 const finish=new Function('btn',src.match(/onFinished: (.+)/)[1]);
 finish(s);expect(fired).toBe(1);expect(s.held).toBe(0);
 s.holding=false;finish(s);expect(fired).toBe(1);
});

test('the standalone auth prompt uses the same readable accent contract',()=>{
 const src=readFileSync(new URL('../../shell-auth/config/Theme.qml',import.meta.url),'utf8');
 const expression=src.match(/readonly property color onAccent: (.+)/)[1];
 const scope={accent:{r:10/255,g:132/255,b:1}};
 if(src.includes('function contrastInk('))functions('shell-auth/config/Theme.qml',['contrastInk','luminance'],scope);
 expect(new Function('s','with(s){return '+expression+'}')(scope)).toBe('#000000');
});
