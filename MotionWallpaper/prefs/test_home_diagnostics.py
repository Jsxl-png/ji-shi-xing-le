"""Protocol-v3 client tests: actual extracted C; no UIKit/native/runtime claims.
Run: python3 test_home_diagnostics.py -v ; python3 -O test_home_diagnostics.py -v
Only standard Python + a discovered C compiler are needed. The independent
contract constants intentionally do not import PMDiagnostics.h as the oracle.
"""
from pathlib import Path
import hashlib
import os
import re
import shlex
import shutil
import subprocess
import tempfile
import unittest

HERE = Path(__file__).resolve().parent
ROOT = HERE.parent
SOURCE = HERE / 'PMPrefsController.m'
CONTRACT_SHA256 = "3ce82c975cc2041bd6590b86c3d97bd7c43e413ffe513240ec6d6415fe83963a"


def source_text():
    return SOURCE.read_text()


def extracted_native():
    text = source_text()
    return text.split('// PM_DIAGNOSTIC_NATIVE_BEGIN:', 1)[1].split('// PM_DIAGNOSTIC_NATIVE_END', 1)[0].split('\n', 1)[1]


class ClientHomeDiagnostics(unittest.TestCase):
    maxDiff = None

    def test_actual_extracted_c(self):
        cc = shlex.split(os.environ.get('CC', ''))
        if not cc:
            found = next((shutil.which(n) for n in ('cc', 'clang', 'gcc') if shutil.which(n)), None)
            if not found:
                self.skipTest('No C compiler: extracted C was NOT executed')
            cc = [found]
        prelude = PRELUDE
        harness = HARNESS
        with tempfile.TemporaryDirectory(prefix='client-home-v3-') as tmp:
            path = Path(tmp) / 'extracted-client.c'
            path.write_text(prelude + '\n' + extracted_native() + '\n' + harness)
            print('\nEXTRACTION source_sha256=' + hashlib.sha256(SOURCE.read_bytes()).hexdigest(), flush=True)
            print('EXTRACTION scalar_sha256=' + hashlib.sha256(extracted_native().encode()).hexdigest(), flush=True)
            print('CONTRACT sha256=' + CONTRACT_SHA256, flush=True)
            for opt in ('-O0', '-O2'):
                binary = Path(tmp) / ('test-' + opt[1:])
                command = cc + ['-std=c11', '-Wall', '-Wextra', '-Werror', opt, str(path), '-o', str(binary)]
                print('COMPILE ' + ' '.join(cc + ['-std=c11', '-Wall', '-Wextra', '-Werror', opt, '<actual-extracted-client.c>', '-o', '<temporary-binary>']), flush=True)
                result = subprocess.run(command, text=True, stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
                print(result.stdout, end='', flush=True)
                self.assertEqual(result.returncode, 0, result.stdout)
                result = subprocess.run([str(binary)], text=True, stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
                print('RUN ' + opt + '\n' + result.stdout, end='', flush=True)
                self.assertEqual(result.returncode, 0, result.stdout)
                self.assertIn('ALL PASS:', result.stdout)

    def test_strict_ui_uses_pair_and_physical_metadata(self):
        text = source_text()
        ui = text.split('static void PMDiagnosticAppendHomeHistory(', 1)[1].split('static NSString *PMDiagnosticDescription(', 1)[0]
        self.assertIn('PMDiagnosticHistoryLayout(meta,&count,&start,&sequence)', ui)
        self.assertIn('for (unsigned n = 0; n < count; ++n)', ui)
        self.assertIn('(start+n) % PM_DIAG_HISTORY_CAPACITY', ui)
        self.assertIn('PMDiagnosticHomeABase+slot', ui)
        self.assertIn('PMDiagnosticHomeBBase+slot', ui)
        self.assertIn('PMDiagnosticHomePairValid(a,b)', ui)
        self.assertIn('PMDiagnosticHomeSummary(summary,sizeof(summary),a,b)', ui)
        self.assertIn('拒绝解析，不推断为空', ui)
        self.assertNotRegex(ui, r'sort|sorted|sortUsing')
        self.assertIn('scene保留位/gate/mount格式错误；拒绝该场景解码', text)
        self.assertIn('runtime保留位非零：拒绝解析未知格式', text)

    def test_truth_boundaries_and_unchanged_generic_caveat(self):
        after = source_text()
        self.assertIn('生命周期行的gate/mount/eligible/player来自上一份reconcile缓存', after)
        for expected in ('nil与explicitSpringBoardHome分别展示', 'nil=>Home未经过独立验证',
                         'rawHome是现有前台分类器原结果', '不是系统原子快照', '顺序采样',
                         '只按各自物理槽metadata顺序', '可能缺失、合并、延后',
                         '诊断实验版（非修复声明）'):
            self.assertIn(expected, after)
        summary = extracted_native().split('static int PMDiagnosticHomeSummary(', 1)[1].split('static int PMDiagnosticSnapshotAge(', 1)[0]
        self.assertIn('canonical && current', summary)
        self.assertNotIn('%p', summary)
        self.assertNotIn('bundleIdentifier', summary)

    def test_request_stays_cached_only(self):
        after = source_text()
        def request(t):
            return t.split('// Explicit one-shot request.', 1)[1].split('// Private, per-library service:', 1)[0]
        for banned in ('PMReconcile(', 'PMShared(', 'PMHomeIsFrontmost(', 'viewIfLoaded',
                       'homeScreenViewController', 'PMReadBool(', 'PMReadObject(', 'PMRegister('):
            self.assertNotIn(banned, request(after))
        native = extracted_native()
        reader = native.split('static int PMDiagnosticReadSnapshot(', 1)[1].split('static int PMDiagnosticHistoryLayout(', 1)[0]
        self.assertEqual(reader.count('notify_get_state(tokens[8]'), 2)
        self.assertIn('i < PM_DIAG_EXTRA_COUNT', reader)
        self.assertIn('!= PMDiagnosticV3', reader)

    def test_contract_wire_constants_and_header_when_v3(self):
        text = source_text()
        for expected in ('PMDiagnosticHomeABase = 68', 'PMDiagnosticHomeBBase = 132',
                         'PMDiagnosticHomeMeta = 196', 'PMDiagnosticV3ExtraCount = 197',
                         'PMDiagnosticV3TokenCount = 206', 'PMDiagnosticV3 = 3'):
            self.assertIn(expected, text)
        header = (ROOT / 'PMDiagnostics.h').read_text()
        if re.search(r'#define\s+PM_DIAG_VERSION\s+UINT64_C\(3\)', header):
            self.assertIn('diagnostics.v3.extra.', header)
            print('HEADER v3 prefix observed; numeric truth remains independently contract-derived', flush=True)
        else:
            print('HEADER pending concurrent runtime update; tests use independent contract-v3 constants; native build NOT claimed', flush=True)


PRELUDE = r'''
/* Independent protocol-v3 constants, transcribed from diagnostic-build6-CONTRACT.md.
 * Do not include the concurrently edited runtime header as the oracle. */
#include <stdint.h>
#include <stddef.h>
#include <stdio.h>
#include <string.h>
#include <stdlib.h>
#define PM_DIAG_VERSION UINT64_C(3)
#define PM_DIAG_SCENE_COUNT 6
#define PM_DIAG_EXTRA_COUNT 197
#define PM_DIAG_TOKEN_COUNT 206
#define PM_DIAG_HISTORY_CAPACITY 64
#define PM_DIAG_HOME_HISTORY_CAPACITY 64
#define PM_DIAG_EXTRA_HOME_A_BASE 68
#define PM_DIAG_EXTRA_HOME_B_BASE 132
#define PM_DIAG_EXTRA_HOME_META 196
#define PM_DIAG_REQUEST "com.penggg.motionwallpaper/diagnostics.request"
#define PM_DIAG_RUNTIME "com.penggg.motionwallpaper/diagnostics.runtime"
#define PM_DIAG_SCENE_PREFIX "com.penggg.motionwallpaper/diagnostics.scene."
#define PM_DIAG_EXTRA_PREFIX "com.penggg.motionwallpaper/diagnostics.v3.extra."
#define PM_DIAG_BIT(n) (UINT64_C(1) << (n))
#define PM_DIAG_INJECTED PM_DIAG_BIT(8)
#define PM_DIAG_READY PM_DIAG_BIT(11)
#define NOTIFY_TOKEN_INVALID (-1)
#define NOTIFY_STATUS_OK 0
enum { PMDiagEventReconcile=1, PMDiagEventSafety=18, PMDiagEventNoncurrentIgnored=24,
       PMDiagGateControlCover=17, PMDiagMountWindowSet=33 };
static uint64_t states[206];
static int calls[206], failToken=-1, failCall, responseCalls, fault, registerCalls, failRegister=-1;
static char registered[206][128];
static int cancelled[206];
static int notify_register_check(const char *name,int *token) {
    int n=registerCalls++;
    if (n==failRegister) return 1;
    snprintf(registered[n],sizeof(registered[n]),"%s",name); *token=n; return 0;
}
static int notify_cancel(int token) { if (token>=0 && token<206) ++cancelled[token]; return 0; }
static int notify_get_state(int token,uint64_t *value) {
    ++calls[token];
    if (token==failToken && (!failCall || calls[token]==failCall)) return 1;
    *value=states[token];
    if (token==8) {
        ++responseCalls;
        if ((fault==1 && responseCalls==2) || (fault==2 && responseCalls==1)) *value=0;
    }
    return 0;
}
'''

HARNESS = r'''
static unsigned checks;
#define CHECK(x) do { ++checks; if (!(x)) { fprintf(stderr,"FAIL line %d: %s\n",__LINE__,#x); exit(1); } } while(0)
static uint64_t meta(unsigned n,unsigned next,uint32_t total) {
    return (uint64_t)n | ((uint64_t)next<<8) | ((uint64_t)total<<16);
}
static uint64_t aword(unsigned sequence) {
    return UINT64_C(4) | (UINT64_C(1)<<3) | (UINT64_C(13)<<8) | ((uint64_t)(sequence&65535)<<32);
}
static uint64_t bword(unsigned sequence) { return PM_DIAG_BIT(36) | ((uint64_t)(sequence&65535)<<48); }
static void reset(void) {
    memset(states,0,sizeof(states)); memset(calls,0,sizeof(calls));
    states[8]=123; states[1]=PM_DIAG_INJECTED | 3;
    failToken=-1; failCall=0; responseCalls=0; fault=0;
}
static void test_layout(void) {
    unsigned n=99,start=99; uint32_t seq=99;
    CHECK(PMDiagnosticHistoryLayout(0,&n,&start,&seq) && !n && !start && !seq);
    CHECK(PMDiagnosticHistoryLayout(meta(1,1,1),&n,&start,&seq) && n==1 && start==0 && seq==1);
    CHECK(PMDiagnosticHistoryLayout(meta(64,0,64),&n,&start,&seq) && n==64 && start==0);
    CHECK(PMDiagnosticHistoryLayout(meta(64,7,71),&n,&start,&seq) && n==64 && start==7);
    for (unsigned i=0;i<64;++i) {
        CHECK(PMDiagnosticHistoryLayout(meta(64,i,UINT32_MAX),&n,&start,&seq));
        CHECK(start==i && n==64 && seq==UINT32_MAX);
    }
    for (unsigned i=65;i<128;++i) CHECK(!PMDiagnosticHistoryLayout(meta(i,0,128),&n,&start,&seq));
    const unsigned reserved[]={7,14,15,48,49,50,51,52,53,54,55,56,57,58,59,60,61,62,63};
    for (unsigned i=0;i<sizeof(reserved)/sizeof(*reserved);++i)
        CHECK(!PMDiagnosticHistoryLayout(meta(1,1,1)|PM_DIAG_BIT(reserved[i]),&n,&start,&seq));
    CHECK(!PMDiagnosticHistoryLayout(meta(0,1,0),&n,&start,&seq));
    CHECK(!PMDiagnosticHistoryLayout(meta(0,0,1),&n,&start,&seq));
    CHECK(!PMDiagnosticHistoryLayout(meta(2,1,2),&n,&start,&seq));
    CHECK(!PMDiagnosticHistoryLayout(meta(2,2,3),&n,&start,&seq));
    CHECK(!PMDiagnosticHistoryLayout(meta(64,1,64),&n,&start,&seq));
    CHECK(!PMDiagnosticHistoryLayout(meta(64,0,63),&n,&start,&seq));
    puts("PASS metadata: zero/1/64/wrap, all 64 saturated cursors, count65..127, reserved and inconsistent metadata rejected");
}
static void test_pairs(void) {
    uint64_t a=aword(65535),b=bword(65535);
    CHECK(PMDiagnosticHomePairValid(a,b));
    CHECK(PMDiagnosticHomePairValid(aword(0),bword(0))); /* seq16 wrap, not empty */
    CHECK(!PMDiagnosticHomePairValid(a,bword(0)));
    CHECK(!PMDiagnosticHomePairValid(0,0));
    for (unsigned i=0;i<8;++i) {
        CHECK(PMDiagnosticHomePairValid((a&~UINT64_C(7))|i,b)==(i==4));
        CHECK(PMDiagnosticEventValid((a&~UINT64_C(7))|i)==(i<7));
    }
    for (unsigned i=0;i<32;++i)
        CHECK(PMDiagnosticHomePairValid((a&~UINT64_C(248))|((uint64_t)i<<3),b)==(i==1 || i==18));
    for (unsigned i=38;i<48;++i) CHECK(!PMDiagnosticHomePairValid(a,b|PM_DIAG_BIT(i)));
    CHECK(!PMDiagnosticHomePairValid(a,b&~PM_DIAG_BIT(36)));
    CHECK(!PMDiagnosticHomePairValid(a,b|3));
    CHECK(!PMDiagnosticHomePairValid(a|((uint64_t)255<<8),b));
    CHECK(!PMDiagnosticHomePairValid(a|((uint64_t)255<<16),b));
    CHECK(!PMDiagnosticHomePairValid(a,b|PM_DIAG_BIT(16)));
    CHECK(!PMDiagnosticHomePairValid(a,b|PM_DIAG_BIT(17)));
    CHECK(!PMDiagnosticHomePairValid(a,b|PM_DIAG_BIT(18)));
    CHECK(!PMDiagnosticHomePairValid(a,b|PM_DIAG_BIT(19)));
    CHECK(!PMDiagnosticHomePairValid(a,b|PM_DIAG_BIT(22)));
    CHECK(!PMDiagnosticHomePairValid(a,b|PM_DIAG_BIT(23)));
    CHECK(!PMDiagnosticHomePairValid(a,b|PM_DIAG_BIT(32)));
    CHECK(!PMDiagnosticHomePairValid(a,b|PM_DIAG_BIT(14)));
    CHECK(!PMDiagnosticHomePairValid(a,b|PM_DIAG_BIT(15)));
    CHECK(PMDiagnosticHomePairValid(a,b|PM_DIAG_BIT(14)|PM_DIAG_BIT(34)));
    CHECK(PMDiagnosticHomePairValid(a,b|PM_DIAG_BIT(15)|PM_DIAG_BIT(32)));
    puts("PASS A/B: scene4 only, real reconcile/safety events, gates/mounts, fresh bit, reserved, kind/known dependencies, wrong pairtag rejected");
}
static void test_summary(void) {
    uint64_t a=aword(1),b=bword(1); char unknown[2048],nil[2048],explicitHome[2048],changed[2048],known[2048];
    int len=PMDiagnosticHomeSummary(unknown,sizeof(unknown),a,b);
    CHECK(len>0 && len<(int)sizeof(unknown));
    CHECK(strstr(unknown,"equal=unknown")); CHECK(strstr(unknown,"loaded=unknown"));
    CHECK(strstr(unknown,"registeredHomeOwner=unknown")); CHECK(strstr(unknown,"visible=unknown"));
    CHECK(strstr(unknown,"canonicalKind=0:unknown")); CHECK(strstr(unknown,"foregroundActive=unknown"));
    CHECK(strstr(unknown,"screen: known=no on=unknown")); CHECK(strstr(unknown,"interpreted=unknown"));
    b|=UINT64_C(1)|(UINT64_C(1)<<2)|PM_DIAG_BIT(4)|PM_DIAG_BIT(12);
    CHECK(PMDiagnosticHomeSummary(nil,sizeof(nil),a,b)>0);
    CHECK(strstr(nil,"result=nil") && strstr(nil,"lifecycleFlag=no") && strstr(nil,"rawHome=yes"));
    b=(b&~UINT64_C(12))|(UINT64_C(2)<<2);
    CHECK(PMDiagnosticHomeSummary(explicitHome,sizeof(explicitHome),a,b)>0);
    CHECK(strcmp(nil,explicitHome) && strstr(explicitHome,"result=explicitSpringBoardHome"));
    b=(b&~UINT64_C(12))|(UINT64_C(3)<<2); b&=~PM_DIAG_BIT(12);
    CHECK(PMDiagnosticHomeSummary(changed,sizeof(changed),a,b)>0);
    CHECK(strcmp(nil,changed) && strstr(changed,"lifecycleFlag=no") && strstr(changed,"result=other/unrecognized"));
    b=bword(1)|PM_DIAG_BIT(13)|PM_DIAG_BIT(14)|PM_DIAG_BIT(15)|PM_DIAG_BIT(16)|
      PM_DIAG_BIT(17)|PM_DIAG_BIT(18)|PM_DIAG_BIT(19)|PM_DIAG_BIT(21)|PM_DIAG_BIT(22)|PM_DIAG_BIT(24)|
      PM_DIAG_BIT(25)|PM_DIAG_BIT(32)|PM_DIAG_BIT(34);
    CHECK(PMDiagnosticHomeSummary(known,sizeof(known),a,b)>0);
    CHECK(strstr(known,"equal=yes") && strstr(known,"loaded=yes") && strstr(known,"registeredHomeOwner=yes"));
    CHECK(strstr(known,"1:SBHomeScreenVC"));
    CHECK(PMDiagnosticHomeSummary(known,3,a,b)>2); /* caller must detect truncation */
    CHECK(PMDiagnosticHomeSummary(known,sizeof(known),a,b^PM_DIAG_BIT(48))>0 && strstr(known,"rejected (not empty)"));
    printf("PASS actual C formatter: unknown availability, nil vs explicitSpringBoardHome, front changed while life=false gives different output, truncation/malformed rejection\n");
    printf("FORMAT unknown:\n%sFORMAT nil/life=false:\n%sFORMAT changed-front/life=false:\n%s",unknown,nil,changed);
}
static void test_physical(void) {
    uint64_t a[64],b[64]; unsigned n,start; uint32_t seq;
    for (unsigned i=0;i<64;++i) { unsigned logical=(i+64-7)%64; a[i]=aword(65500+logical); b[i]=bword(65500+logical); }
    CHECK(PMDiagnosticHistoryLayout(meta(64,7,65543),&n,&start,&seq));
    /* total 65543 % 64 == 7; sequence16 crosses 65535->0 inside this ring. */
    for (unsigned i=0;i<n;++i) {
        unsigned slot=(start+i)%64;
        CHECK(PMDiagnosticHomePairValid(a[slot],b[slot]));
        CHECK((uint16_t)(a[slot]>>32)==(uint16_t)(65500+i));
    }
    CHECK(PMDiagnosticHistoryLayout(meta(64,29,UINT32_MAX),&n,&start,&seq));
    for (unsigned i=0;i<64;++i) { a[i]=aword(65535); b[i]=bword(65535); }
    for (unsigned i=0;i<n;++i) CHECK(PMDiagnosticHomePairValid(a[(start+i)%64],b[(start+i)%64]));
    puts("PASS physical ring order: 64-wrap and seq16-wrap; fullsequence saturation with repeated tag65535 is not empty and is not sorted");
}
static void test_reads(void) {
    int tokens[206]; PMDiagnosticSnapshot snap;
    for (unsigned i=0;i<206;++i) tokens[i]=(int)i;
    reset(); CHECK(PMDiagnosticReadSnapshot(tokens,123,&snap)==PMDiagnosticComplete);
    CHECK(calls[8]==2 && calls[1]==1 && calls[0]==0);
    for (unsigned i=2;i<8;++i) CHECK(calls[i]==1);
    for (unsigned i=0;i<197;++i) CHECK(calls[i+9]==1);
    for (unsigned i=0;i<197;++i) {
        reset(); failToken=(int)i+9;
        CHECK(PMDiagnosticReadSnapshot(tokens,123,&snap)==PMDiagnosticExtraReadFailed);
        CHECK(calls[i+9]==1 && calls[8]==1);
        for (unsigned j=0;j<i;++j) CHECK(calls[j+9]==1);
        for (unsigned j=i+1;j<197;++j) CHECK(calls[j+9]==0);
    }
    for (unsigned i=2;i<8;++i) {
        reset(); failToken=(int)i;
        CHECK(PMDiagnosticReadSnapshot(tokens,123,&snap)==PMDiagnosticSceneReadFailed);
        CHECK(calls[9]==0);
    }
    reset(); failToken=1; CHECK(PMDiagnosticReadSnapshot(tokens,123,&snap)==PMDiagnosticRuntimeReadFailed);
    reset(); CHECK(PMDiagnosticReadSnapshot(tokens,0,&snap)==PMDiagnosticPending && calls[8]==0);
    reset(); fault=2; CHECK(PMDiagnosticReadSnapshot(tokens,123,&snap)==PMDiagnosticPending && calls[1]==0);
    reset(); fault=1; CHECK(PMDiagnosticReadSnapshot(tokens,123,&snap)==PMDiagnosticPending);
    CHECK(calls[205]==1 && calls[8]==2);
    reset(); failToken=8; failCall=2;
    CHECK(PMDiagnosticReadSnapshot(tokens,123,&snap)==PMDiagnosticPending && calls[205]==1);
    reset(); failToken=8; failCall=1;
    CHECK(PMDiagnosticReadSnapshot(tokens,123,&snap)==PMDiagnosticPending && calls[1]==0);
    reset(); states[1]=PM_DIAG_INJECTED|2;
    CHECK(PMDiagnosticReadSnapshot(tokens,123,&snap)==PMDiagnosticIncompatible);
    CHECK(calls[205]==1 && calls[8]==2); /* no early v2 bypass of required reads */
    reset(); states[1]=3; CHECK(PMDiagnosticReadSnapshot(tokens,123,&snap)==PMDiagnosticIncompatible);
    reset(); states[1]=PM_DIAG_INJECTED|4; CHECK(PMDiagnosticReadSnapshot(tokens,123,&snap)==PMDiagnosticIncompatible);
    puts("PASS notify fault model: all197 extras required, each197 read failure rejected; all6 scenes/runtime failures; nonce before/after/zero and v2/v4/noninjected rejection");
}
static void test_register(void) {
    int tokens[206]; memset(registered,0,sizeof(registered)); registerCalls=0; failRegister=-1;
    for (unsigned i=0;i<206;++i) tokens[i]=-1;
    CHECK(PMDiagnosticRegisterChecks(tokens)); CHECK(registerCalls==205 && tokens[8]==-1);
    for (unsigned i=0;i<197;++i) {
        char expected[128]; snprintf(expected,sizeof(expected),"com.penggg.motionwallpaper/diagnostics.v3.extra.%u",i);
        CHECK(!strcmp(registered[i+8],expected) && tokens[i+9]==(int)i+8);
    }
    memset(cancelled,0,sizeof(cancelled)); PMDiagnosticCancelTokens(tokens);
    for (unsigned i=0;i<206;++i) CHECK(tokens[i]==-1);
    for (unsigned i=0;i<205;++i) CHECK(cancelled[i]==1);
    for (int i=0;i<205;++i) {
        registerCalls=0; failRegister=i;
        for (unsigned j=0;j<206;++j) tokens[j]=-1;
        CHECK(!PMDiagnosticRegisterChecks(tokens)); CHECK(registerCalls==i+1);
        PMDiagnosticCancelTokens(tokens);
    }
    failRegister=-1;
    puts("PASS register/cancel fault model: v3 names for extras0..196;205 registrations + response at slot8;every registration failure rejects;cancel resets all206 tokens");
}
static void test_age(void) {
    uint32_t seconds;
    CHECK(PMDiagnosticSnapshotAge(PM_DIAG_READY,(UINT64_C(20)<<32)|10,&seconds) && seconds==10);
    CHECK(!PMDiagnosticSnapshotAge(0,(UINT64_C(20)<<32)|10,&seconds));
    CHECK(!PMDiagnosticSnapshotAge(PM_DIAG_READY,(UINT64_C(20)<<32),&seconds));
    CHECK(!PMDiagnosticSnapshotAge(PM_DIAG_READY,(UINT64_C(10)<<32)|20,&seconds));
    CHECK(!PMDiagnosticSnapshotAge(PM_DIAG_READY,(UINT64_C(0xffffffff)<<32)|20,&seconds));
    puts("PASS unchanged snapshot-age conservative zero/saturation/backward/ready handling");
}
int main(void) {
    test_layout(); test_pairs(); test_summary(); test_physical(); test_reads(); test_register(); test_age();
    printf("ALL PASS: %u checks; extracted client scalar C only, not UIKit/native runtime validation\n",checks);
    return 0;
}
'''

if __name__ == '__main__':
    unittest.main(verbosity=2)
