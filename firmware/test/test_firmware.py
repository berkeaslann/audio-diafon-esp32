"""Tests the firmware without an intercom: the real code from the .ino runs on the computer against line recordings of real calls.
The unit's behaviour (how long it ignores the key, how it opens, callers giving up) is varied. Usage: python test_firmware.py  (no g++: DIAFON_TEST_SSH=<machine with g++>)"""
import numpy as np, subprocess, os, shutil, sys, tempfile
K=os.path.dirname(os.path.abspath(__file__)); INO=open(K+"/../diafon/diafon.ino",encoding="utf-8").read()
def cut(a,b,last=False): i=INO.index(a); j=INO.index(b,i); return INO[i:INO.index("\n",j)+1 if last else j]
assert "{PIN_KEY, max(DOOR_CONFIRM_MS, ringRemaining()), CONFIRM_DOOR}" in INO and "PRESS_MS = 300, VIDEO_WAIT_MS = 2500" in INO
assert "const uint32_t hold = max(CONFIRM_MS, ringRemaining());" in INO
V=np.load(K+"/line-samples.npz")   # samples from the real line at the board's line rate (16129/s, 8 bit), with the flat code replaced by 212
P={k[2:]:V[k] for k in V if k.startswith("p_")}; ALL=[(V[k],k.split("|")[1]) for k in sorted(V) if k[0]=="t"]
array=lambda label,v: f"static const uint8_t {label}[]={{{','.join(map(str,v))}}};\n"
cpp='''#include <cstdint>
#include <cstdio>
#include <cstring>
#include <cmath>
#include <vector>
#include <string>
#include <algorithm>
#define FLAT "212"
#define PANEL "1=1"
using std::max; using std::min; typedef int esp_err_t; enum{ESP_OK=0}; enum{INPUT,OUTPUT_OPEN_DRAIN}; enum{LOW,HIGH};
static const int PIN_TALK=5,PIN_KEY=6; static const uint32_t LINE_RATE=16129,PRESS_MS=300,VIDEO_WAIT_MS=2500; static double clockSamples=0; static uint32_t millis(){return 100000+(uint32_t)(clockSamples*1000/LINE_RATE);}
static int pinModes[10]; static void pinMode(int p,int k){pinModes[p]=k;} static void digitalWrite(int,int){}
struct esp_timer_create_args_t{void(*callback)(void*);const char*name;}; typedef int esp_timer_handle_t; static int esp_timer_create(const esp_timer_create_args_t*,int*){return 0;} static int esp_timer_start_periodic(int,int){return 0;}
typedef int QueueHandle_t; static QueueHandle_t messages=0; static int toMv(int,int r){return r;}
'''+cut("static const float BIT","\n",True)+cut("static const int THRESHOLD","\n",True)+cut("enum : uint8_t { CONFIRM_OPEN","static uint32_t ringRemaining()",True)+'''
static std::vector<std::string> received; static void xQueueSend(int,const Message*m,int){received.push_back(std::string(m->t)+(m->ours?" ours":" theirs"));}
'''+cut("// Line messages","static volatile uint32_t squeal")+"".join(array("d_"+k,v) for k,v in P.items())+"".join(array(f"t{i}",v) for i,(v,_) in enumerate(ALL))+'''
static int failures=0,checks=0; static void check(bool ok,const std::string&label){checks++; if(!ok){failures++; if(failures<=15)printf("  FAIL %s\\n",label.c_str());}}
struct Playback{double start;const uint8_t*v;int n;}; static uint32_t seed=1; static int noise(int g){seed=seed*1103515245+12345; return g?(int)((seed>>16)%(2*g+1))-g:0;}
struct Result{double openedAt=-1;int presses=0,pressesWhileOpen=0,races=0;double longest=0,doneAt=-1;int confirm=0;bool stuck=false;};
// T: the unit ignores the key during the first T s of ringing. edge: the press must start after T; otherwise holding is enough. D: shortest press that counts.
// Earliest tap 0.25 s: the server cannot send a command before the call message (0.19 s) is over.
static Result simulate(double tap,double T,bool edge,double D,double giveUp,double wallKey,bool confirmLost,bool bell,bool hang){
  std::vector<Playback> y; Result r; const double B=0.2; if(bell)y.push_back({B,d_bell,(int)sizeof d_bell}); else y.push_back({B,d_security,(int)sizeof d_security});
  const double ringAt=B+0.03; if(giveUp>0)y.push_back({ringAt+giveUp,d_gaveUp,(int)sizeof d_gaveUp});
  bool open=false,commanded=false,before=false,fromUs=false; double pressT=-1; clockSamples+=LINE_RATE*60.0; const double S0=clockSamples; long i=0; lastConfirm=0;
  for(;;i++){ const double t=i/(double)LINE_RATE; clockSamples=S0+i; if(t>ringAt+tap+9)break;
    int v=0; for(auto&q:y){long k=(long)((t-q.start)*LINE_RATE+1e-6); if(k>=0&&k<q.n)v=max(v,(int)q.v[k]);} lineSample(max(0,(v<<4)+noise(40)));
    if(!commanded&&t>=ringAt+tap){commanded=true; const Step a[]={{PIN_TALK,max(CONFIRM_MS,ringRemaining()),CONFIRM_OPEN}}; startSeq(a,1);}
    if(i%16==0&&!(hang&&commanded))runSeq(); if(i%1613==0)watchdog(nullptr);
    const bool b=pinModes[PIN_TALK]==OUTPUT_OPEN_DRAIN; if(b&&!before){pressT=t;r.presses++;if(open&&t-ringAt-r.openedAt>0.3)r.pressesWhileOpen++; else if(open)r.races++;} if(b)r.longest=max(r.longest,t-pressT);
    if(commanded&&!qLen&&r.doneAt<0&&!hang)r.doneAt=t-ringAt-tap; before=b; const bool alive=giveUp<=0||t<ringAt+giveUp;
    bool opens=!open&&alive&&b&&t-pressT>=D&&t>=ringAt+T&&(!edge||pressT>=ringAt+T); if(!open&&wallKey>0&&alive&&t>=ringAt+wallKey)opens=true;
    if(opens){open=true;r.openedAt=t-ringAt; if(!confirmLost){y.push_back({max(t+0.10,B+0.52),bell?d_ourOpen:d_ourC212,bell?(int)sizeof d_ourOpen:(int)sizeof d_ourC212});}}
  } r.confirm=lastConfirm; r.stuck=pinModes[PIN_TALK]!=INPUT; release(PIN_TALK); qLen=qPos=0; return r; }
// Door: the unit sends its message 0.51 s after the key is released; a press that starts before T is ignored. both: talk key first when nothing is ringing.
struct Door{int presses=0,openings=0,pressesAfter=0,confirm=0;double doneAt=-1,longest=0;bool stuck=false;};
static bool anyStuck(){return pinModes[PIN_KEY]!=INPUT||pinModes[PIN_TALK]!=INPUT;}
static Door door(double tap,double T,bool both){
  std::vector<Playback> y; Door r; const double B=0.2,ringAt=B+0.03; if(!both)y.push_back({B,d_bell,(int)sizeof d_bell}); clockSamples+=LINE_RATE*60.0; const double S0=clockSamples; bool commanded=false,before=false,beforeTalk=false; double pressT=0; lastConfirm=0;
  for(long i=0;;i++){ const double t=i/(double)LINE_RATE; clockSamples=S0+i; if(t>ringAt+tap+9)break; int v=0; for(auto&q:y){long k=(long)((t-q.start)*LINE_RATE+1e-6); if(k>=0&&k<q.n)v=max(v,(int)q.v[k]);} lineSample(max(0,(v<<4)+noise(40)));
    if(!commanded&&t>=ringAt+tap){commanded=true; if(both){const Step a[]={{PIN_TALK,PRESS_MS,0},{-1,VIDEO_WAIT_MS,0},{PIN_KEY,DOOR_CONFIRM_MS,CONFIRM_DOOR}};startSeq(a,3);}else{const Step a[]={{PIN_KEY,max(DOOR_CONFIRM_MS,ringRemaining()),CONFIRM_DOOR}};startSeq(a,1);}}
    if(i%16==0)runSeq(); if(i%1613==0)watchdog(nullptr); const bool b=pinModes[PIN_KEY]==OUTPUT_OPEN_DRAIN,k=pinModes[PIN_TALK]==OUTPUT_OPEN_DRAIN;
    if(k&&!beforeTalk)y.push_back({t+0.14,d_ourOpen,(int)sizeof d_ourOpen}); beforeTalk=k; if(b&&!before){r.presses++;pressT=t;if(r.openings)r.pressesAfter++;} if(b)r.longest=max(r.longest,t-pressT);
    if(!b&&before&&t-pressT>=0.1&&(both||pressT>=ringAt+T)){r.openings++;y.push_back({t+0.51,d_door,(int)sizeof d_door});} before=b; if(commanded&&!qLen&&r.doneAt<0)r.doneAt=t-ringAt-tap; }
  r.confirm=lastConfirm; r.stuck=anyStuck(); qLen=qPos=0; release(PIN_KEY); return r; }
static std::string label(const char*b,double d,double T,bool k,double D){char s[120];snprintf(s,sizeof s,"%s tap %.1f ignore %.1f %s shortest %.2f",b,d,T,k?"edge":"level",D);return s;}
int main(){
  const uint8_t*tv[]={'''+",".join(f"t{i}" for i in range(len(ALL)))+'''}; const int tn[]={'''+",".join(f"sizeof t{i}" for i in range(len(ALL)))+'''}; const char*tb[]={'''+",".join('"%s"'%x[1] for x in ALL)+'''};
  for(int g:{0,100,200,300}){int ok=0; for(int i=0;i<'''+str(len(ALL))+''';i++){received.clear(); for(int k=0;k<tn[i];k++,clockSamples++)lineSample(max(0,(tv[i][k]<<4)+noise(g))); for(int k=0;k<800;k++,clockSamples++)lineSample(0); std::string h=received.empty()?"":received[0]; const bool o=h==tb[i]&&received.size()==(tb[i][0]?1u:0u); ok+=o; if(g<=200)check(o,std::string("decoding: expected '")+tb[i]+"' got '"+h+"'");} printf("real recording, added noise +-%d (signal ~1160-1820): %d/'''+str(len(ALL))+''' correct\\n",g,ok);}
  ringStart=0; int races=0; double latest=0,total=0;int n=0,firstPress=0;
  for(int z=0;z<2;z++)for(double T=0;T<=3.01;T+=0.25)for(int k=0;k<2;k++)for(double D:{0.03,0.15,0.25})for(double d=0.25;d<=8;d+=(d<4?0.25:1)){ringStart=0; Result r=simulate(d,T,k,D,0,0,false,z,false); const std::string a=label(z?"bell":"security",d,T,k,D);
    check(r.openedAt>=0&&r.confirm>0,a+": did not open"); check(r.pressesWhileOpen==0,a+": pressed while the line was open"); check(!r.stuck&&r.longest<3.5,a+": key held too long"); check(r.doneAt>0&&r.doneAt<5.3,a+": exceeded the server's time limit"); latest=max(latest,r.openedAt-d); total+=r.openedAt-d;n++; firstPress+=r.confirm==1;}
  printf("opening: %d cases, average %.2f s, latest %.2f s, on the first press %d%%\\n",n,total/n,latest,100*firstPress/n);
  {ringStart=0; Door r=door(1,0,true); check(r.confirm==1&&r.presses==1&&r.openings==1&&!r.stuck,"door, not ringing: single press"); printf("door, not ringing: %d presses, %d openings, %.2f s\\n",r.presses,r.openings,r.doneAt);}
  double latestDoor=0; for(double T=0;T<=3.21;T+=0.2)for(double d=0.25;d<=8;d+=0.25){ringStart=0; Door r=door(d,T,false); char x[120];snprintf(x,sizeof x,"door, bell: tap %.2f ignore %.1f confirm %d presses %d openings %d after %d time %.2f",d,T,r.confirm,r.presses,r.openings,r.pressesAfter,r.doneAt); check(r.confirm>0&&r.openings==1&&!r.pressesAfter&&!r.stuck&&r.longest<0.35&&r.doneAt<7.5&&(d<T||r.presses==1),x); latestDoor=max(latestDoor,r.doneAt);} printf("door, while ringing: latest %.2f s\\n",latestDoor);
  for(double d=0.25;d<=4;d+=0.3){ringStart=0; Result r=simulate(d,99,false,.03,0,0,false,false,false); check(r.confirm==-1&&!r.stuck&&r.presses==2&&r.doneAt<5.3,"the unit never opens");
    for(double v=max(d+0.05,0.45);v<d+4;v+=0.35){ringStart=0; r=simulate(d,99,false,.03,v,0,false,false,false); {char x[120];snprintf(x,sizeof x,"caller gave up: tap %.2f gave up %.2f confirm %d stuck %d done %.2f",d,v,r.confirm,r.stuck,r.doneAt);check(!r.stuck&&(r.confirm==-2||(r.confirm==-1&&v>d+1.2)),x);} check(r.confirm!=-2||r.doneAt<v-d+0.2,"key is released at once when the caller gives up");}
    for(double e=d+0.05;e<d+2;e+=0.3){ringStart=0; r=simulate(d,99,false,.03,0,e,false,false,false); {char x[120];snprintf(x,sizeof x,"opened on the wall unit: tap %.2f opened %.2f confirm %d while open %d stuck %d",d,e,r.confirm,r.pressesWhileOpen,r.stuck);check(r.confirm>0&&r.pressesWhileOpen==0&&!r.stuck,x);} races+=r.races;}
    ringStart=0; r=simulate(d,99,false,.03,0,0,false,false,true); check(!r.stuck&&r.longest<3.75,"loop hangs, the watchdog releases");}
  printf("presses that overlap the wall key within 0.3 s: %d\\n",races); int lost=0; for(double d=0.25;d<=6;d+=0.3){ringStart=0; Result r=simulate(d,2.5,false,.03,0,0,true,false,false); lost=max(lost,r.pressesWhileOpen); check(!r.stuck,"confirmation lost: key is released");} printf("extra presses with the line open when the confirmation is lost: %d\\n",lost);
  for(double T:{3.2,3.4,3.6,4.0}){int a=0,t=0; for(double d=0.25;d<=3;d+=0.1){ringStart=0; a+=simulate(d,T,true,.03,0,0,false,false,false).confirm>0; t++;} printf("if the unit ignores the first %.1f s (worst kind), early taps that still open: %d/%d\\n",T,a,t);}
  printf(failures?"RESULT: %d FAILED (%d checks)\\n":"RESULT: all passed (%d failed, %d checks)\\n",failures,checks); return failures>0; }
'''
if shutil.which("g++"):
    with tempfile.TemporaryDirectory() as t:
        open(t+"/k.cpp","w",encoding="utf-8").write(cpp); r=subprocess.run(["g++","-O2","-w","-o",t+"/k",t+"/k.cpp"]).returncode or subprocess.run([t+"/k"],timeout=120).returncode
else:
    c="T=$(mktemp -d) && cd $T && cat > k.cpp && g++ -O2 -w -o k k.cpp && ./k; r=$?; rm -rf $T; exit $r"
    r=subprocess.run(["ssh","-o","ConnectTimeout=6",os.environ["DIAFON_TEST_SSH"],c],input=cpp.encode(),timeout=300).returncode
sys.exit(r)
