#!/usr/bin/env python3
"""Portable v3 runtime checks: execute extracted production C++, never UIKit.

Run with python3 [-O] -m unittest -v test_home_runtime.py. CXX is optional;
otherwise c++, clang++, clang++-16, g++ are discovered. All generated binaries
and translation units live in TemporaryDirectory, not the project. CHECK remains
active under -DNDEBUG; Python unittest checks remain active under python -O.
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

ROOT = Path(__file__).resolve().parent
SOURCE = (ROOT / 'Tweak.xm').read_text()
HEADER = (ROOT / 'PMDiagnostics.h').read_text()


def extract_function(source, name):
    match = re.search(r'^static [^\n;]+\b' + re.escape(name) + r'\([^;{]*\) \{', source, re.M)
    if not match:
        raise ValueError('missing function ' + name)
    # Lexically balance braces, ignoring Objective-C/C strings and comments.
    start = match.start()
    i, depth, state = source.index('{', match.start()), 0, 'code'
    while i < len(source):
        c, n = source[i], source[i:i+2]
        if state == 'code':
            if n == '//': state = 'line'; i += 1
            elif n == '/*': state = 'block'; i += 1
            elif c in ('"', "'"): state = c
            elif c == '{': depth += 1
            elif c == '}':
                depth -= 1
                if depth == 0: return source[start:i+1]
        elif state == 'line':
            if c == '\n': state = 'code'
        elif state == 'block':
            if n == '*/': state = 'code'; i += 1
        elif c == '\\': i += 1
        elif c == state: state = 'code'
        i += 1
    raise ValueError('unbalanced function ' + name)


PREAMBLE = r'''
#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <vector>
#include "PMDiagnostics.h"
using BOOL = bool;
using NSUInteger = size_t;
#define YES true
#define NO false
#define CHECK(c) do { if (!(c)) { std::fprintf(stderr,"CHECK failed line %d: %s\n",__LINE__,#c); std::exit(2); } ++checks; } while(0)
static unsigned long checks;
static const int NOTIFY_TOKEN_INVALID = -1, NOTIFY_STATUS_OK = 0;
static uint64_t PMDiagnosticExtras[PM_DIAG_EXTRA_COUNT], PMSceneDiagnostics[PM_DIAG_SCENE_COUNT];
static int PMDiagnosticExtraTokens[PM_DIAG_EXTRA_COUNT], PMDiagnosticSceneTokens[PM_DIAG_SCENE_COUNT];
static int PMDiagnosticRequestToken=0, PMDiagnosticRuntimeToken=1, PMDiagnosticResponseToken=8;
static uint64_t PMRuntimeDiagnostic=PM_DIAG_VERSION|PM_DIAG_INJECTED;
static uint32_t PMLastReconcileSeconds=123, clockValue=125;
static unsigned clockCalls;
static uint32_t PMDiagnosticSeconds(void) { ++clockCalls; return clockValue; }
static uint32_t PMHomeHistorySequence;
static unsigned PMHomeHistoryCount, PMHomeHistoryNext;
static uint64_t PMHomeHistoryLastA, PMHomeHistoryLastB;
static BOOL PMHomeHistoryLastKnown;
static BOOL PMHomeFrontEventPending, PMHomeVisible, PMSafetyPass, PMScreenKnown, PMScreenOn;
struct TestController { unsigned kind; };
struct TestScene { int activationState; };
static TestScene *PMHomeInactiveScene;
static const int UISceneActivationStateForegroundActive = 0;
static unsigned PMDiagnosticHomeKind(TestController *controller) { return controller ? controller->kind : 0; }
static uint32_t PMHistorySequence;
static unsigned PMHistoryCount, PMHistoryNext;
static uint64_t PMHistoryPollPayload[6], PMHistoryLastPayload, PMHistoryLayoutPayload[6];
static BOOL PMHistoryPollKnown[6], PMHistoryLastKnown, PMHistoryLayoutKnown[6];
static uint64_t wire[PM_DIAG_TOKEN_COUNT], requestNonce;
static int failWrite=-1, attempts, posts, failGet;
static std::vector<int> written;
static int notify_get_state(int token, uint64_t *out) { if(failGet) return 1; *out=token==0?requestNonce:wire[token]; return 0; }
static int notify_set_state(int token,uint64_t value) {
    int attempt=attempts++;
    if(attempt==failWrite) return 1;
    CHECK(token>=0 && token<PM_DIAG_TOKEN_COUNT);
    wire[token]=value; written.push_back(token); return 0;
}
static int notify_post(const char *name) { CHECK(std::strcmp(name,PM_DIAG_RESPONSE)==0); ++posts; return 0; }
'''

RING_MAIN = r'''
static uint64_t aPayload(unsigned event=PMDiagEventReconcile, unsigned flags=5, unsigned gate=13) {
    return 4 | ((uint64_t)event<<3) | ((uint64_t)gate<<8) | ((uint64_t)flags<<24);
}
static void clearHome() {
    std::memset(PMDiagnosticExtras,0,sizeof(PMDiagnosticExtras));
    PMHomeHistorySequence=PMHomeHistoryCount=PMHomeHistoryNext=0;
    PMHomeHistoryLastA=PMHomeHistoryLastB=0; PMHomeHistoryLastKnown=false;
}
static void ringTests() {
    CHECK(PM_DIAG_VERSION==3 && PM_DIAG_EXTRA_COUNT==197 && PM_DIAG_TOKEN_COUNT==206);
    CHECK(PM_DIAG_EXTRA_HOME_A_BASE==68 && PM_DIAG_EXTRA_HOME_B_BASE==132 && PM_DIAG_EXTRA_HOME_META==196);
    CHECK(std::strcmp(PM_DIAG_EXTRA_PREFIX,"com.penggg.motionwallpaper/diagnostics.v3.extra.")==0);
    const uint64_t fresh=UINT64_C(1)<<36, actual=UINT64_C(1)<<37;
    clearHome();
    CHECK(PMDiagnosticHomeRecord(aPayload(),fresh|1|(1ULL<<4)|(1ULL<<12),10));
    CHECK(!PMDiagnosticHomeRecord(aPayload(PMDiagEventSafety),fresh|1|(1ULL<<4)|(1ULL<<12),11));
    CHECK(PMHomeHistoryCount==1);
    // Same owner/lifecycle/gate13, changed front result must NOT be lost.
    CHECK(PMDiagnosticHomeRecord(aPayload(),fresh|1|(3ULL<<2)|(1ULL<<4),12));
    CHECK(PMHomeHistoryCount==2 && ((PMDiagnosticExtras[69]>>8)&255)==13);
    CHECK(PMDiagnosticHomeRecord(aPayload(),fresh|actual,13));
    CHECK(PMDiagnosticHomeRecord(aPayload(),fresh|actual,14));
    CHECK(PMDiagnosticHomeRecord(aPayload(),fresh,15));
    CHECK(!PMDiagnosticHomeRecord(aPayload(PMDiagEventSafety),fresh,16));
    // All exported B bits participate in dedup; reserved input never leaks.
    for(unsigned bit=0;bit<38;++bit) {
        if(bit==36) continue;
        CHECK(PMDiagnosticHomeRecord(aPayload(),fresh|(UINT64_C(1)<<bit),20));
        CHECK(PMDiagnosticHomeRecord(aPayload(),fresh,21));
    }
    CHECK(!PMDiagnosticHomeRecord(aPayload(),fresh|PM_DIAG_HOME_CONTEXT_RESERVED_MASK,22));
    clearHome();
    for(unsigned i=0;i<130;++i) {
        CHECK(PMDiagnosticHomeRecord(aPayload(),fresh|i,i));
        uint64_t meta=PMDiagnosticExtras[196];
        CHECK((meta&PM_DIAG_HISTORY_META_RESERVED_MASK)==0);
        CHECK((meta&127)==(i<64?i+1:64));
        CHECK(((meta>>8)&63)==(i+1)%64);
        CHECK((uint32_t)(meta>>16)==i+1);
    }
    CHECK(PMHomeHistoryCount==64 && PMHomeHistoryNext==2);
    unsigned start=(PMHomeHistoryNext+64-PMHomeHistoryCount)%64;
    for(unsigned i=0;i<64;++i) {
        unsigned slot=(start+i)%64, expected=66+i;
        uint64_t a=PMDiagnosticExtras[68+slot], b=PMDiagnosticExtras[132+slot];
        CHECK((b&PM_DIAG_HOME_CONTEXT_MASK)==(fresh|expected));
        CHECK(PM_DIAG_HOME_PAIR_SEQUENCE(a)==PM_DIAG_HOME_CONTEXT_SEQUENCE(b));
        CHECK(PM_DIAG_HOME_PAIR_SEQUENCE(a)==expected+1);
        CHECK((b&PM_DIAG_HOME_CONTEXT_RESERVED_MASK)==0);
        CHECK((a>>48)==expected);
        CHECK(((a>>8)&255)==13 && (a&7)==4);
    }
    clearHome(); PMHomeHistorySequence=65534;
    CHECK(PMDiagnosticHomeRecord(aPayload(),fresh,65534));
    CHECK(PMDiagnosticHomeRecord(aPayload(),fresh|1,65536));
    CHECK(PM_DIAG_HOME_PAIR_SEQUENCE(PMDiagnosticExtras[68])==65535);
    CHECK(PM_DIAG_HOME_PAIR_SEQUENCE(PMDiagnosticExtras[69])==0);
    CHECK(PM_DIAG_HOME_CONTEXT_SEQUENCE(PMDiagnosticExtras[133])==0);
    CHECK((PMDiagnosticExtras[69]>>48)==65535);
    CHECK((uint32_t)(PMDiagnosticExtras[196]>>16)==65536);
    clearHome(); PMHomeHistorySequence=UINT32_MAX-1;
    CHECK(PMDiagnosticHomeRecord(aPayload(),fresh,UINT32_MAX));
    CHECK(PMDiagnosticHomeRecord(aPayload(),fresh|1,UINT32_MAX));
    CHECK(PMHomeHistorySequence==UINT32_MAX && PMHomeHistoryNext==2);
    CHECK(PM_DIAG_HOME_PAIR_SEQUENCE(PMDiagnosticExtras[68])==65535);
    CHECK(PM_DIAG_HOME_PAIR_SEQUENCE(PMDiagnosticExtras[69])==65535);
    CHECK((PMDiagnosticExtras[68]>>48)==65535 && (PMDiagnosticExtras[69]>>48)==65535);
    CHECK((PMDiagnosticExtras[196]&PM_DIAG_HISTORY_META_RESERVED_MASK)==0);
    // Dedicated ring cannot mutate generic extras0..67.
    for(unsigned i=0;i<68;++i) CHECK(PMDiagnosticExtras[i]==0);
    PMSceneDiagnostics[4]=13ULL<<40;
    PMDiagnosticRecord(4,PMDiagEventReconcile,5); CHECK(PMHistoryCount==1);
    PMDiagnosticRecord(4,PMDiagEventSafety,5); CHECK(PMHistoryCount==1);
    PMDiagnosticRecord(6,PMDiagEventFrontChanged,0); CHECK(PMHistoryCount==2);
    PMDiagnosticRecord(4,PMDiagEventSafety,5); CHECK(PMHistoryCount==3);
}
'''

PUBLISH_MAIN = r'''
static void initTokens() {
    for(unsigned i=0;i<PM_DIAG_SCENE_COUNT;++i) PMDiagnosticSceneTokens[i]=i+2;
    for(unsigned i=0;i<PM_DIAG_EXTRA_COUNT;++i) PMDiagnosticExtraTokens[i]=i+9;
    for(unsigned i=0;i<PM_DIAG_TOKEN_COUNT;++i) wire[i]=0x1122334400000000ULL+i;
}
static void prepareAttempt(uint64_t nonce,int failure=-1) {
    requestNonce=nonce; failWrite=failure; failGet=0; attempts=posts=0; written.clear();
}
static void publisherTests() {
    initTokens();
    std::vector<uint64_t> before(wire,wire+PM_DIAG_TOKEN_COUNT);
    prepareAttempt(1); PMPublishDiagnostics(NO); CHECK(attempts==0 && posts==0);
    prepareAttempt(0); PMPublishDiagnostics(YES); CHECK(attempts==0 && posts==0);
    prepareAttempt(2); failGet=1; PMPublishDiagnostics(YES); CHECK(attempts==0 && posts==0);
    // All 197 registrations are mandatory, even physical unused slots.
    for(unsigned i=0;i<PM_DIAG_EXTRA_COUNT;++i) {
        int old=PMDiagnosticExtraTokens[i]; PMDiagnosticExtraTokens[i]=-1;
        prepareAttempt(3); PMPublishDiagnostics(YES); CHECK(attempts==0 && posts==0);
        PMDiagnosticExtraTokens[i]=old;
    }
    for(unsigned i=0;i<6;++i) {
        int old=PMDiagnosticSceneTokens[i]; PMDiagnosticSceneTokens[i]=-1;
        prepareAttempt(3); PMPublishDiagnostics(YES); CHECK(attempts==0 && posts==0);
        PMDiagnosticSceneTokens[i]=old;
    }
    // Invalidation failure cannot touch ANY snapshot state; nonce is consumed.
    prepareAttempt(10,0); PMPublishDiagnostics(YES); CHECK(attempts==1 && posts==0);
    CHECK(std::memcmp(before.data(),wire,sizeof(wire))==0);
    prepareAttempt(10); PMPublishDiagnostics(YES); CHECK(attempts==0 && posts==0);
    // Every state-write failure (runtime,6scenes,197extras,finalecho) fails closed.
    // Write ordinal0=invalidate,1=runtime,2..7=scenes,8..204=extras,205=echo.
    for(int failure=1;failure<=205;++failure) {
        prepareAttempt(1000+failure,failure); PMPublishDiagnostics(YES);
        CHECK(attempts==failure+1 && posts==0 && wire[8]==0);
        prepareAttempt(1000+failure); PMPublishDiagnostics(YES); CHECK(attempts==0 && posts==0);
    }
    for(unsigned i=0;i<PM_DIAG_EXTRA_COUNT;++i) PMDiagnosticExtras[i]=0xfedc000000000000ULL+i;
    prepareAttempt(5000); PMPublishDiagnostics(YES);
    CHECK(attempts==206 && posts==1 && wire[8]==5000);
    CHECK(written.size()==206 && written[0]==8 && written[1]==1 && written.back()==8);
    for(unsigned i=0;i<6;++i) CHECK(written[2+i]==(int)i+2);
    for(unsigned i=0;i<197;++i) {
        CHECK(written[8+i]==(int)i+9); CHECK(wire[i+9]==PMDiagnosticExtras[i]);
    }
    CHECK(wire[11]==(123ULL|(125ULL<<32)));
    CHECK((wire[1]&255)==3);
    PMDiagnosticExtras[196]^=1234;
    prepareAttempt(5000); PMPublishDiagnostics(YES); CHECK(attempts==0 && posts==0 && wire[8]==5000);
    prepareAttempt(5001); PMPublishDiagnostics(YES); CHECK(posts==1 && wire[8]==5001);
    prepareAttempt(5000); PMPublishDiagnostics(YES); CHECK(attempts==0 && posts==0 && wire[8]==5001);
    // 1 failed invalidation +205 failed writes +2 successes consumed=208.
    for(unsigned i=0;i<816;++i) {
        prepareAttempt(10000+i); PMPublishDiagnostics(YES); CHECK(posts==1 && attempts==206);
    }
    before.assign(wire,wire+PM_DIAG_TOKEN_COUNT);
    prepareAttempt(999999); PMPublishDiagnostics(YES); CHECK(attempts==0 && posts==0);
    CHECK(std::memcmp(before.data(),wire,sizeof(wire))==0);
    prepareAttempt(10); PMPublishDiagnostics(YES); CHECK(attempts==0 && posts==0);
    // Registry exhaustion blocks diagnostics only; new cache records still work.
    unsigned next=PMHomeHistoryNext;
    CHECK(PMDiagnosticHomeRecord(4|(1ULL<<3)|(13ULL<<8),(1ULL<<36)|(1ULL<<37),1));
    CHECK(PMHomeHistoryNext==(next+1)%64);
}
int main() { contextTests(); ringTests(); publisherTests(); std::printf("PASS runtime extracted-C++ CHECKs=%lu\n",checks); }
'''


def extracted_context_probe():
    sampler = extract_function(SOURCE, 'PMCaptureHomeDiagnostic')
    start = sampler.index('    uint64_t state = PMSceneDiagnostics[4];')
    stop = sampler.index('    if (PMDiagnosticHomeRecord(', start)
    expression = sampler[start:stop]
    # Only language adapter: Objective-C property syntax -> equivalent C++ field.
    expression = expression.replace('scene.activationState', 'scene->activationState')
    return r'''
static void captureExpression(uint64_t reconcileContext, uint64_t sceneState, uint64_t bits, unsigned kind=1) {
    TestController first{kind}, second{kind};
    BOOL singletonGetter=bits&(1ULL<<13), registered=bits&(1ULL<<18), visible=bits&(1ULL<<19);
    TestController *current=(bits&(1ULL<<15))?&first:nullptr;
    TestController *canonical=(bits&(1ULL<<14))?((bits&(1ULL<<16))?current:&second):nullptr;
    BOOL view=bits&(1ULL<<17), controlCover=bits&(1ULL<<26), cover=bits&(1ULL<<27), home=bits&(1ULL<<28), retired=bits&(1ULL<<38);
    PMHomeVisible=bits&(1ULL<<20); PMScreenKnown=bits&(1ULL<<24); PMScreenOn=bits&(1ULL<<25);
    PMHomeFrontEventPending=bits&(1ULL<<37); PMSafetyPass=bits&(1ULL<<39);
    TestScene firstScene{(bits&(1ULL<<22))?0:1};
    TestScene *scene=(bits&(1ULL<<21))?&firstScene:nullptr;
    PMHomeInactiveScene=(bits&(1ULL<<23))?scene:nullptr;
    PMSceneDiagnostics[4]=sceneState;
''' + expression + r'''
    PMDiagnosticHomeRecord(payload,context,123);
}
static void contextTests() {
    const uint64_t fresh=1ULL<<36, gate=13ULL<<40;
    const unsigned standalone[]={13,15,17,18,19,20,24,25,26,27,28,37};
    for(unsigned bit:standalone) {
        PMHomeHistoryLastKnown=false;
        captureExpression(0,gate,1ULL<<bit);
        unsigned slot=(PMHomeHistoryNext+63)%64;
        uint64_t expected=fresh|(1ULL<<bit);
        if(bit==15) expected|=1ULL<<32;
        CHECK((PMDiagnosticExtras[132+slot]&PM_DIAG_HOME_CONTEXT_MASK)==expected);
        CHECK(((PMDiagnosticExtras[68+slot]>>8)&255)==13);
    }
    for(unsigned bit=0;bit<13;++bit) {
        PMHomeHistoryLastKnown=false; captureExpression(1ULL<<bit,gate,0);
        CHECK((PMDiagnosticExtras[132+(PMHomeHistoryNext+63)%64]&PM_DIAG_HOME_CONTEXT_MASK)==(fresh|(1ULL<<bit)));
    }
    for(unsigned bit=0;bit<3;++bit) {
        PMHomeHistoryLastKnown=false; captureExpression(0,gate|(1ULL<<bit),0);
        CHECK((PMDiagnosticExtras[132+(PMHomeHistoryNext+63)%64]&PM_DIAG_HOME_CONTEXT_MASK)==(fresh|(1ULL<<(29+bit))));
    }
    // Unavailable canonical never produces equality, even both nil.
    PMHomeHistoryLastKnown=false; captureExpression(0,gate,1ULL<<16);
    CHECK((PMDiagnosticExtras[132+(PMHomeHistoryNext+63)%64]&(1ULL<<16))==0);
    for(unsigned kind=1;kind<=3;++kind) {
        PMHomeHistoryLastKnown=false;
        captureExpression(0,gate,(1ULL<<14)|(1ULL<<15)|(1ULL<<16),kind);
        uint64_t b=PMDiagnosticExtras[132+(PMHomeHistoryNext+63)%64];
        CHECK(PM_DIAG_HOME_CURRENT_KIND(b)==kind && PM_DIAG_HOME_CANONICAL_KIND(b)==kind);
        CHECK(b&(1ULL<<16));
    }
    PMHomeHistoryLastKnown=false;
    captureExpression(0,gate,(1ULL<<21)|(1ULL<<22)|(1ULL<<23));
    CHECK((PMDiagnosticExtras[132+(PMHomeHistoryNext+63)%64]&PM_DIAG_HOME_CONTEXT_MASK)==(fresh|(7ULL<<21)));
    // A actual flags use current/life/visible and final scene cache verbatim.
    PMHomeHistoryLastKnown=false;
    captureExpression(0,gate|(1ULL<<5)|(1ULL<<6)|(1ULL<<7)|(1ULL<<48),
                      (1ULL<<15)|(1ULL<<19)|(1ULL<<20)|(1ULL<<38)|(1ULL<<39));
    uint64_t a=PMDiagnosticExtras[68+(PMHomeHistoryNext+63)%64];
    CHECK(((a>>24)&255)==255 && ((a>>16)&255)==1 && ((a>>3)&31)==PMDiagEventSafety);
    std::memset(PMDiagnosticExtras,0,sizeof(PMDiagnosticExtras));
    PMHomeHistorySequence=PMHomeHistoryCount=PMHomeHistoryNext=0;
    PMHomeHistoryLastKnown=false;
}
'''


def translation_unit():
    return (PREAMBLE + '\n' + extract_function(SOURCE, 'PMDiagnosticHomeRecord') + '\n' +
            extract_function(SOURCE, 'PMDiagnosticRecord') + '\n' +
            extract_function(SOURCE, 'PMPublishDiagnostics') + '\n' + extracted_context_probe() + RING_MAIN + PUBLISH_MAIN)


class RuntimeSourceContracts(unittest.TestCase):
    def test_sampler_is_only_real_main_reconcile_tail(self):
        reconcile = extract_function(SOURCE, 'PMReconcile')
        sampler = extract_function(SOURCE, 'PMCaptureHomeDiagnostic')
        self.assertEqual(SOURCE.count('PMCaptureHomeDiagnostic('), 2)
        self.assertIn('if (!PMReady || PMReconciling || !NSThread.isMainThread) return;', reconcile)
        self.assertEqual(reconcile.count('PMHomeIsFrontmost()'), 1)
        tail = 'PMCaptureHomeDiagnostic(context, controlCover, cover, home, safetyRetired[4]);\n    PMPublishDiagnostics(NO);\n    PMReconciling = NO;'
        self.assertIn(tail, reconcile)
        self.assertLess(reconcile.index('PMRecordSceneEvent(PMSafetyPass'), reconcile.index(tail))
        self.assertIn('(reconcileContext & UINT64_C(8191))', sampler)
        for banned in ('PMHomeIsFrontmost(', 'PMAdopt(', 'PMRegister(', 'PMReconcile(', 'PMSchedule(',
                       'PMSetTimer(', 'PMResolve', 'PMMount(', 'loadPath:', '.view;', '.subviews',
                       'PMReadBool(', 'PMRefreshScreen(', 'PMPath(', 'stat(', 'notify_'):
            self.assertNotIn(banned, sampler)
        self.assertIn('UIView *view = current.viewIfLoaded;', sampler)
        self.assertIn('PMHasObjectGetter(iconsClass, singleton)', sampler)
        self.assertIn('PMHasObjectGetter(icons, @"homeScreenViewController")', sampler)
        self.assertIn('[candidate isKindOfClass:UIViewController.class] ? candidate : nil', sampler)
        self.assertIn('canonical && current && canonical == current', sampler)
        self.assertIn('view && [[PMHosts objectForKey:view] isEqualToString:@"home"]', sampler)
        self.assertIn('if (PMDiagnosticHomeRecord(payload, context, PMLastReconcileSeconds)) PMHomeFrontEventPending = NO;', sampler)
        # No gate13/eligible/front condition can prevent capture.
        self.assertEqual(sampler.count('PMDiagnosticHomeRecord('), 1)
        self.assertNotIn('return;', sampler)
        self.assertNotIn('PMDiagGateAccepted', sampler)

    def test_marker_does_not_replace_global_front_event(self):
        event = extract_function(SOURCE, 'PMRecordSceneEvent')
        self.assertIn('if (event == PMDiagEventFrontChanged) PMHomeFrontEventPending = YES;', event)
        self.assertIn('PMDiagnosticRecord((unsigned)index, event, flags);', event)
        self.assertIn('(void)owner; PMRecordSceneEvent(PMDiagEventFrontChanged, nil); PMReconcile(); PMSchedule();', SOURCE)
        self.assertEqual(SOURCE.count('PMHomeFrontEventPending = YES;'), 1)
        self.assertEqual(SOURCE.count('PMHomeFrontEventPending = NO;'), 1)

    def test_request_remains_cached_memory_and_clock_only(self):
        publisher = extract_function(SOURCE, 'PMPublishDiagnostics')
        for banned in ('PMCaptureHomeDiagnostic', 'PMDiagnosticHomeRecord', 'PMHomeFrontEventPending',
                       'PMReconcile(', 'PMObject(', 'PMShared(', 'PMHomeIsFrontmost(', 'PMAdopt(',
                       'PMPath(', 'PMVisible(', 'PMSchedule(', 'PMSetTimer('):
            self.assertNotIn(banned, publisher)
        self.assertIn('static uint64_t consumed[1024];', publisher)
        self.assertIn('i < PM_DIAG_EXTRA_COUNT', publisher)
        self.assertLess(publisher.index('consumed[consumedCount++] = nonce;'), publisher.index('notify_set_state('))
        self.assertIn('(void)token; PMPublishDiagnostics(YES); // Cached state only, never start/load/reconcile.', SOURCE)

    def test_new_declarations_are_before_use(self):
        self.assertLess(SOURCE.index('static uint64_t PMDiagnosticExtras['), SOURCE.index('static BOOL PMDiagnosticHomeRecord('))
        for name in ('PMHasObjectGetter', 'PMObject', 'PMVisible', 'PMDiagnosticHomeKind'):
            self.assertLess(SOURCE.index(extract_function(SOURCE, name)), SOURCE.index('static void PMCaptureHomeDiagnostic('))

    def test_inverse_observation_only_patch_is_exact_pristine_build5(self):
        restored = SOURCE.replace('// Fixed numeric-only v3 caches; the generic v2 ring below is unchanged.',
                                  '// Fixed numeric-only v2 caches. No object identity or media is retained here.', 1)
        start = restored.index('static BOOL PMHomeFrontEventPending;')
        stop = restored.index('static uint32_t PMHistorySequence;', start)
        restored = restored[:start] + restored[stop:]
        start = restored.index('// Diagnostic-only, typed canonical probe:')
        stop = restored.index('static void PMReconcile(void) {', start)
        restored = restored[:start] + restored[stop:]
        marker = ('    // Observational only: do not replace the original global event or its flags.\n'
                  '    if (event == PMDiagEventFrontChanged) PMHomeFrontEventPending = YES;\n')
        call = ('    // One fresh, sequential main-thread context; never classify front again.\n'
                '    PMCaptureHomeDiagnostic(context, controlCover, cover, home, safetyRetired[4]);\n')
        self.assertEqual(restored.count(marker), 1)
        self.assertEqual(restored.count(call), 1)
        restored = restored.replace(marker, '', 1).replace(call, '', 1)
        self.assertEqual(hashlib.sha256(restored.encode()).hexdigest(),
                         'cdb610e4526dc1c1242c7305e93511d77d504652e39926115f9a7a605f30da50')


class RuntimeExecutable(unittest.TestCase):
    def test_extracted_cpp_normal_and_optimized(self):
        command = shlex.split(os.environ.get('CXX', ''))
        if not command:
            compiler = next((shutil.which(n) for n in ('c++', 'clang++', 'clang++-16', 'g++') if shutil.which(n)), None)
            self.assertIsNotNone(compiler, 'C++ compiler required for extracted production tests')
            command = [compiler]
        with tempfile.TemporaryDirectory(prefix='pm-home-runtime-') as tmp:
            directory = Path(tmp)
            unit = directory/'runtime.cpp'
            unit.write_text(translation_unit())
            for label, flags in (('normal', ['-O0']), ('optimized', ['-O2', '-DNDEBUG'])):
                with self.subTest(mode=label):
                    binary = directory/label
                    build = subprocess.run(command + ['-std=c++17', '-Wall', '-Wextra', '-Werror', '-Wno-unused-function', '-I', str(ROOT)] + flags + [str(unit), '-o', str(binary)], capture_output=True, text=True, timeout=120)
                    self.assertEqual(build.returncode, 0, build.stdout + build.stderr)
                    run = subprocess.run([str(binary)], capture_output=True, text=True, timeout=60)
                    self.assertEqual(run.returncode, 0, run.stdout + run.stderr)
                    self.assertRegex(run.stdout, r'PASS runtime extracted-C\+\+ CHECKs=[1-9][0-9]+')
                    print(label + ': ' + run.stdout.strip(), flush=True)


if __name__ == '__main__':
    unittest.main(verbosity=2)
