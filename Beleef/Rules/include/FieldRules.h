#ifndef BELEEF_FIELD_RULES_H
#define BELEEF_FIELD_RULES_H
#include <stdint.h>
#ifdef __cplusplus
extern "C" {
#endif
typedef struct {
    double ax, ay, bx, by;
} BLWall;
/* Check the raw data. No coordinate is snapped, extended or deleted. */
int32_t bl_usable(double ax, double ay, double bx, double by, double base, double height);
/* A wall endpoint is open if it is farther than tolerance from every OTHER wall.
   Returns -1 for invalid inputs. No assumption that an open end is a defect. */
int32_t bl_open_ends(const BLWall *walls, int32_t count, double tolerance);
int32_t bl_duplicate_pairs(const BLWall *walls, int32_t count, double tolerance);
/* Wall spans through a user-placed room marker. These are scan estimates.
   All four corners must intersect on both finite segments. Never extend or snap. */
typedef struct {
    double along, across;
    int32_t plus_u, minus_u, plus_v, minus_v;
} BLSpan;
int32_t bl_spans(const BLWall *walls, int32_t count, double x, double y,
                 const double *otherXY, int32_t otherCount, BLSpan *out);
/* All answers are supplied explicitly, with codes from BLAnswer. */
typedef enum {
    BLUnknown = 0, BLYes = 1, BLNo = 2, BLNotInspected = 3, BLNotApplicable = 4
} BLAnswer;
typedef struct {
    int32_t answered, all_ni, issue, needs_evidence;
} BLReview;
BLReview bl_review(int32_t clean, int32_t undamaged, int32_t working,
                   int32_t tests_working, int32_t has_evidence);
#ifdef __cplusplus
}
#endif
#endif
