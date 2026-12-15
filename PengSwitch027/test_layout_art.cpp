#include <algorithm>
#include <cassert>
#include <cmath>
#include <cstdio>
#include <cstring>
#include <iterator>
#include "prefs/PSPreviewFit.h"
#include "PSReferenceData.h"

static void preview() {
    unsigned count=0;
    for (double width : {51.,64.}) for (double size : {27.,31.}) {
        if (width==64 && size==31) continue;
        double nominal=width==64?2.4192:3.456;
        for (double available : {92.,136.,183.,220.,244.,254.,260.,320.,390.,768.}) {
            for (int a=60;a<=180;a+=5) for (int b=60;b<=180;b+=5) {
                double on=a/100.,off=b/100.;
                auto fit=PSPreviewFitForTrack(width,nominal,size,on,off,available);
                auto swapped=PSPreviewFitForTrack(width,nominal,size,off,on,available);
                assert(fit.height==swapped.height && fit.scale==swapped.scale);
                assert(fit.scale>0 && fit.scale<=nominal && fit.height>=136);
                assert(width*fit.scale<=available+1e-7);
                if (available>=std::max(width,width-31+std::max(on,off)*size)*nominal)
                    assert(std::abs(fit.scale-nominal)<1e-8);
                for (bool rtl : {false,true}) for (bool state : {false,true}) {
                    double diameter=(state?on:off)*size*fit.scale;
                    double edge=std::abs((state!=rtl?1:-1)*(width-31)*fit.scale/2.)+diameter/2.;
                    assert(edge<=available/2.+1e-7);
                    assert(std::max(diameter,31*fit.scale)+16<=fit.height+1e-7);
                    ++count;
                }
            }
        }
    }
    assert(PSPreviewFitForTrack(51,3.456,31,1.,1.,320).height==136);
    assert(PSPreviewFitForTrack(51,3.456,31,1.8,.6,320).height==209);
    assert(PSPreviewFitForTrack(51,3.456,27,.6,1.8,320).height==184);
    std::printf("PASS: %u preview endpoint checks; normal=136pt, max 27pt=184pt, max 31pt=209pt\n",count);
}

static void artwork() {
    static_assert(std::size(PSRefScenes)==68 && std::size(PSRefGroups)==187);
    static_assert(std::size(PSRefOps)==1085 && std::size(PSRefPathData)==4438);
    size_t g=0,p=0,paths=0,letters=0;
    for (const auto &scene : PSRefScenes) {
        assert(scene.first==g && scene.count && g+scene.count<=std::size(PSRefGroups));
        for (int n=0;n<scene.count;n++) {
            const auto &group=PSRefGroups[g++];
            assert(group.key && *group.key && group.first==p && group.count);
            assert(p+group.count<=std::size(PSRefOps));
            for (int j=0;j<group.count;j++) {
                const auto &op=PSRefOps[p++];
                assert(std::strchr("reltp",op.op) && op.op && op.alpha>=0 && op.alpha<=1);
                if (op.op=='t') { assert(op.text && *op.text && !std::strcmp(group.key,"mark")); ++letters; }
                if (op.op!='p') continue;
                assert(op.path==paths);
                for (;;) {
                    assert(paths<std::size(PSRefPathData));
                    float tag=PSRefPathData[paths++];
                    if (tag==-1) break;
                    assert(tag>=0 && tag<=4 && std::floor(tag)==tag);
                    const int args[]={0,2,2,4,6};
                    for(int k=0;k<args[static_cast<int>(tag)];k++) {
                        assert(paths<std::size(PSRefPathData));
                        assert(std::isfinite(PSRefPathData[paths++]));
                    }
                }
            }
        }
    }
    assert(g==187 && p==1085 && paths==4438 && letters==6);
    std::puts("PASS: 68 scenes, 187 groups, 1085 ops, 4438 path scalars, 6 text marks");
}
int main(){preview();artwork();}
