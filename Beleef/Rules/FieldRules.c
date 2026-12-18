#include "FieldRules.h"
#include <math.h>
#include <stddef.h>

int32_t bl_usable(double ax, double ay, double bx, double by, double base, double height) {
    if (!isfinite(ax) || !isfinite(ay) || !isfinite(bx) || !isfinite(by) ||
        !isfinite(base) || !isfinite(height)) return 0;
    if (fabs(ax)>10000 || fabs(ay)>10000 || fabs(bx)>10000 || fabs(by)>10000 ||
        fabs(base)>200 || height<=0 || height>50) return 0;
    const double length = hypot(bx-ax,by-ay);
    return length>0.01 && length<=200;
}

static int valid(const BLWall *walls, int32_t count, double tol) {
    if (count < 0 || count > 2048 || (count && !walls) ||
        !isfinite(tol) || tol<0 || tol>1) return 0;
    for (int i=0; i<count; ++i) {
        BLWall w=walls[i];
        if (!bl_usable(w.ax,w.ay,w.bx,w.by,0,1)) return 0;
    }
    return 1;
}

static double distance_to_segment(double x, double y, BLWall w) {
    const double dx=w.bx-w.ax, dy=w.by-w.ay;
    const double t=fmin(1, fmax(0, ((x-w.ax)*dx + (y-w.ay)*dy)/(dx*dx+dy*dy)));
    return hypot(x-(w.ax+t*dx), y-(w.ay+t*dy));
}

int32_t bl_open_ends(const BLWall *walls, int32_t count, double tolerance) {
    if (!valid(walls,count,tolerance)) return -1;
    int32_t open=0;
    for (int i=0; i<count; ++i) {
        const BLWall w = walls[i];
        int a=0, b=0;
        for (int j=0; j<count && !(a&&b); ++j) {
            if (i==j) continue;
            if (!a) a = distance_to_segment(w.ax,w.ay,walls[j])<=tolerance;
            if (!b) b = distance_to_segment(w.bx,w.by,walls[j])<=tolerance;
        }
        open += !a + !b;
    }
    return open;
}

int32_t bl_duplicate_pairs(const BLWall *walls, int32_t count, double tolerance) {
    if (!valid(walls,count,tolerance)) return -1;
    int32_t pairs=0;
    for (int i=0; i<count; ++i) {
        const BLWall a = walls[i];
        for (int j=i+1;j<count;++j) {
            const BLWall b=walls[j];
            if ((hypot(a.ax-b.ax,a.ay-b.ay)<=tolerance && hypot(a.bx-b.bx,a.by-b.by)<=tolerance) ||
                (hypot(a.ax-b.bx,a.ay-b.by)<=tolerance && hypot(a.bx-b.ax,a.by-b.ay)<=tolerance)) ++pairs;
        }
    }
    return pairs;
}

BLReview bl_review(int32_t clean, int32_t undamaged, int32_t working,
                   int32_t tests_working, int32_t has_evidence) {
    const int32_t values[] = {clean,undamaged,working};
    BLReview result = {1,1,0,0};
    for (int i=0;i<(tests_working?3:2);++i) {
        const int32_t v=values[i];
        if (v<=BLUnknown || v>BLNotApplicable) result.answered=0;
        if (v!=BLNotInspected) result.all_ni=0;
        if (v==BLNo) result.issue=1;
        if ((v==BLNo || v==BLYes) && !has_evidence) result.needs_evidence=1;
    }
    return result;
}

typedef struct { double x,y; } Vec;
static Vec subtract(Vec a,Vec b) { return (Vec){a.x-b.x,a.y-b.y}; }
static double dot(Vec a,Vec b) { return a.x*b.x + a.y*b.y; }
static double cross(Vec a,Vec b) { return a.x*b.y - a.y*b.x; }
static Vec edge_a(BLWall w) { return (Vec){w.ax,w.ay}; }
static Vec edge_b(BLWall w) { return (Vec){w.bx,w.by}; }
static Vec edge_dir(BLWall w) { return subtract(edge_b(w),edge_a(w)); }
static Vec unit(BLWall w) {
    Vec v=edge_dir(w);
    double n=hypot(v.x,v.y);
    return (Vec){v.x/n,v.y/n};
}

/* Ray contains the anchor at zero. Reject non-intersecting finite walls, including ties. */
static int hit(const BLWall *walls,int n, Vec o, Vec d, double *distance) {
    int index=-1;
    double best=INFINITY, next=INFINITY;
    for (int i=0; i<n; ++i) {
        Vec a=subtract(edge_a(walls[i]),o), v=edge_dir(walls[i]);
        double det=cross(d,v);
        if (fabs(det)<1e-9) continue;
        double t=cross(a,v)/det, s=cross(a,d)/det;
        if (t<=0 || s<0 || s>1) continue;
        if (t<best) { next=best; best=t; index=i; }
        else if (t<next) next=t;
    }
    if (index<0 || best<0.10 || next-best<0.04) return -1;
    *distance=best;
    return index;
}

/* Intersection parameters refer to the measured segments. T junctions are valid.
   Epsilon is only for floating-point roundoff (<= 0.2 micrometres at 200 m). */
static int meet(BLWall s, BLWall t, Vec *corner) {
    Vec a=edge_a(s), b=edge_a(t), u=edge_dir(s), v=edge_dir(t);
    double div=cross(u,v);
    if (fabs(div)<1e-9 || fabs(dot(unit(s),unit(t))) > 0.00873) return 0;
    double p=cross(subtract(b,a),v)/div, q=cross(subtract(b,a),u)/div;
    if (p< -1e-9 || p>1+1e-9 || q< -1e-9 || q>1+1e-9) return 0;
    *corner=(Vec){a.x+p*u.x,a.y+p*u.y};
    return 1;
}

/* Convex quadrilateral. A fifth wall partly inside the boundary disqualifies it.
   No guessed split across an L-shaped or open-plan space. */
static int intersects_inside(Vec a, Vec b, const Vec *corners, double margin) {
    double low=0, high=1;
    double sign=cross(subtract(corners[1],corners[0]),subtract(corners[2],corners[1]))>0 ? 1 : -1;
    for (int i=0; i<4; ++i) {
        Vec o=corners[i], edge=subtract(corners[(i+1)%4],o);
        double scale=hypot(edge.x,edge.y);
        double f=sign*cross(edge,subtract(a,o)) - margin*scale;
        double g=sign*cross(edge,subtract(b,o)) - margin*scale;
        if (f<0 && g<0) return 0;
        if (f<0) low=fmax(low,f/(f-g));
        if (g<0) high=fmin(high,f/(f-g));
        if (high<low) return 0;
    }
    return 1;
}

int32_t bl_spans(const BLWall *walls, int32_t count, double x, double y,
                 const double *otherXY, int32_t otherCount, BLSpan *out) {
    if (!out || !valid(walls,count,0) || count<4 || !isfinite(x) || !isfinite(y) ||
        otherCount<0 || otherCount>2048 || (otherCount && !otherXY)) return 0;
    Vec o={x,y};
    int nearest=0;
    double best=INFINITY;
    for (int i=0; i<count; ++i) {
        double distance=distance_to_segment(x,y,walls[i]);
        if (distance<best) { nearest=i; best=distance; }
    }
    if (best<0.10) return 0;
    Vec u=unit(walls[nearest]), v={-u.y,u.x};
    Vec directions[4]={u,v,{-u.x,-u.y},{-v.x,-v.y}};
    int k[4]; double spans[4]; Vec corners[4];
    for (int i=0; i<4; ++i) {
        k[i]=hit(walls,count,o,directions[i],&spans[i]);
        if (k[i]<0 || fabs(dot(unit(walls[k[i]]),directions[i]))>0.00873) return 0;
        for (int j=0; j<i; ++j) if (k[j]==k[i]) return 0;
    }
    for (int i=0; i<4; ++i) {
        if (!meet(walls[k[i]],walls[k[(i+1)%4]],&corners[i])) return 0;
    }
    if (!intersects_inside(o,o,corners,0.05)) return 0;
    for (int i=0;i<otherCount;++i) {
        Vec p={otherXY[2*i],otherXY[2*i+1]};
        if (!isfinite(p.x) || !isfinite(p.y) || intersects_inside(p,p,corners,-0.01)) return 0;
    }
    for (int i=0; i<count; ++i) {
        if (i==k[0] || i==k[1] || i==k[2] || i==k[3]) continue;
        BLWall w=walls[i];
        if (intersects_inside(edge_a(w),edge_b(w),corners,0.001)) return 0;
    }
    *out=(BLSpan){spans[0]+spans[2],spans[1]+spans[3],k[0],k[2],k[1],k[3]};
    return 1;
}
