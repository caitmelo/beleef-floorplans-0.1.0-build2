#include "FieldRules.h"
#include <assert.h>
#include <math.h>
#include <stdio.h>
#include <string.h>

int main(void) {
    assert(bl_usable(0,0,3,4,-1,2.4));
    assert(!bl_usable(0,0,NAN,1,0,2));
    assert(!bl_usable(0,0,1,1,INFINITY,2));
    assert(!bl_usable(0,0,0,0,0,2));
    assert(!bl_usable(0,0,1,1,0,-3));
    assert(!bl_usable(0,0,201,0,0,2));
    BLWall edges[] = { {0,0,5,0}, {5,0,5,3}, {5,3,0,3}, {0,3,0,0},
                      {0,1,2,1}, {5,0,0,0} };
    BLWall saved[6]; memcpy(saved,edges,sizeof edges);
    assert(bl_open_ends(edges,4,.10)==0);
    assert(bl_open_ends(edges,3,.10)==2);
    assert(bl_open_ends(edges,5,.10)==1);
    assert(bl_duplicate_pairs(edges,5,.04)==0);
    assert(bl_duplicate_pairs(edges,6,.04)==1);
    assert(bl_open_ends(NULL,0,.10)==0);
    assert(bl_open_ends(NULL,1,.10)==-1);
    assert(bl_open_ends(edges,2049,.10)==-1);
    assert(!memcmp(saved,edges,sizeof edges));
    edges[3].by=.40;
    assert(bl_open_ends(edges,4,.10)==2);
    assert(edges[3].by==.40);
    int combinations=0;
    for (int c=0;c<5;++c) for (int d=0;d<5;++d) for (int w=0;w<5;++w)
    for (int works=0;works<2;++works) for (int has=0;has<2;++has) {
        BLReview r=bl_review(c,d,w,works,has);
        assert(r.answered==(c!=0 && d!=0 && (!works || w!=0)));
        assert(r.issue==(c==2 || d==2 || (works && w==2)));
        assert(r.all_ni==(c==3 && d==3 && (!works || w==3)));
        int any_claim=(c==1 || c==2 || d==1 || d==2 || (works && (w==1 || w==2)));
        assert(r.needs_evidence==(any_claim && !has));
        ++combinations;
    }
    assert(!bl_review(7,1,1,1,1).answered);
    printf("PASS: geometry validation, openings, duplicates, immutability and %d answer combinations + invalid input.\n", combinations);
}
