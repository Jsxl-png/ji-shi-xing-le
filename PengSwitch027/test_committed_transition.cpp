#include <cassert>
#include "PSCommittedTransition.h"
int main() {
    // Host animated=NO must not be forwarded here: global caller requests the
    // theme renderer's motion, while all normal lifecycle gates remain strict.
    assert(PSShouldAnimateCommittedSwitchChange(1,1,1,0,0,0,1,1,1,1,0));
    assert(PSShouldAnimateCommittedSwitchChange(1,1,1,0,0,0,1,1,1,1,0));
    assert(!PSShouldAnimateCommittedSwitchChange(0,1,1,0,0,0,1,1,1,1,0));
    assert(!PSShouldAnimateCommittedSwitchChange(1,0,1,0,0,0,1,1,1,1,0));
    assert(!PSShouldAnimateCommittedSwitchChange(1,1,0,0,0,0,1,1,1,1,0));
    assert(!PSShouldAnimateCommittedSwitchChange(1,1,1,1,0,0,1,1,1,1,0));
    assert(!PSShouldAnimateCommittedSwitchChange(1,1,1,0,1,0,1,1,1,1,0));
    assert(!PSShouldAnimateCommittedSwitchChange(1,1,1,0,0,0,0,1,1,1,0));
    assert(!PSShouldAnimateCommittedSwitchChange(1,1,1,0,0,0,1,0,1,1,0));
    assert(!PSShouldAnimateCommittedSwitchChange(1,1,1,0,0,0,1,1,0,1,0));
    assert(!PSShouldAnimateCommittedSwitchChange(1,1,1,0,0,0,1,1,1,0,0));
    assert(!PSShouldAnimateCommittedSwitchChange(1,1,1,0,0,0,1,1,1,1,1));
}
