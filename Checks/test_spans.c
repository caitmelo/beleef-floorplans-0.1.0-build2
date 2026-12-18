#include "FieldRules.h"
#include <math.h>
#include <assert.h>
#include <stdio.h>
#include <string.h>

int main(void) {
    BLWall walls[]={{0,0,5,0},{5,0,5,3},{5,3,0,3},{0,3,0,0},{2,0,2,0.2}};
    BLSpan result={0};
    assert(bl_spans(walls,4,2,1,NULL,0,&result));
    assert(result.along==5 && result.across==3);
    assert(result.plus_u==1 && result.minus_u==3);
    assert(!bl_spans(walls,3,2,1,NULL,0,&result));
    assert(!bl_spans(walls,5,2.5,1,NULL,0,&result)); /* short inside stub */
    double label[]={1.5,1.5};
    assert(!bl_spans(walls,4,2,1,label,1,&result)); /* two room names */
    label[0]=6;
    assert(bl_spans(walls,4,2,1,label,1,&result));
    assert(!bl_spans(walls,4,-1,1,NULL,0,&result)); /* exterior pin */
    assert(!bl_spans(walls,4,0,1,NULL,0,&result)); /* pin on wall */
    walls[3].by=.001;
    assert(!bl_spans(walls,4,2,1,NULL,0,&result)); /* no invented closure */
    walls[3].by=0;
    walls[4]=walls[0];
    assert(!bl_spans(walls,5,2,1,NULL,0,&result)); /* duplicate support */
    walls[4]=(BLWall){3.25,-1,3.25,4};
    assert(bl_spans(walls,5,2,1,NULL,0,&result)); /* real T junctions */
    assert(result.along==3.25 && result.across==3);
    walls[4].ay=.05;
    assert(!bl_spans(walls,5,2,1,NULL,0,&result)); /* T junction gap */
    for (int i=0;i<3600;++i) {
        double a=i*0.00174532925199433, c=cos(a), s=sin(a);
        BLWall rotated[4];
        for (int j=0;j<4;j++) {
            BLWall w=walls[(j+i)%4];
            rotated[j]=(BLWall){c*w.ax-s*w.ay+17,s*w.ax+c*w.ay-39,
                                c*w.bx-s*w.by+17,s*w.bx+c*w.by-39};
        }
        BLWall before[4]; memcpy(before,rotated,sizeof rotated);
        assert(bl_spans(rotated,4,2*c-s+17,2*s+c-39,NULL,0,&result));
        assert(fabs(result.along-5)<1e-8 && fabs(result.across-3)<1e-8);
        assert(!memcmp(rotated,before,sizeof rotated));
    }
    BLWall sample[]={{0,0,7,0},{7,0,7,3.3},{7,3.3,4.3,3.3},{4.3,0,4.3,4.8},{4.3,4.8,0,4.8},{0,4.8,0,0}};
    double anchor1[]={2,2.2}, anchor2[]={5.6,1.65};
    assert(bl_spans(sample,6,2,2.2,anchor2,1,&result));
    assert(fabs(fmax(result.along,result.across)-4.8)<0.00001);
    assert(fabs(fmin(result.along,result.across)-4.3)<0.00001);
    assert(bl_spans(sample,6,5.6,1.65,anchor1,1,&result));
    assert(fabs(fmax(result.along,result.across)-3.3)<0.00001);
    assert(fabs(fmin(result.along,result.across)-2.7)<0.00001);
    puts("PASS: 3,600 rotated, translated and reordered rectangles, finite T junctions, competing labels, duplicates, interior stubs, exterior pins and gaps.");
}
