"""The species of make_birds.py: their measures and colours (sRGB)."""
from __future__ import annotations

import sys

import numpy as np

_m = sys.modules.get("__main__") if hasattr(sys.modules.get("__main__"), "Bird") else sys.modules["make_birds"]
Bird, bands, mix, smooth = _m.Bird, _m.bands, _m.mix, _m.smooth


def full(s, c):
    return np.broadcast_to(np.asarray(c, float), (*np.shape(s), 3)).copy()


class Pigeon(Bird):
    body, width, deep, neck, neck_r, head_r = .175, .046, 1.0, .022, .025, .0165
    bill, bill_color, leg_color = (.017, .0042, .18), (.17, .16, .17), (.66, .22, .20)
    eye = (.0036, (.80, .30, .08), (.62, .60, .58))
    small = 0.0068
    span, elbow, wrist, hand = .305, (.18, -.08), (.38, .06), (.58, .01)
    secondary, primary, primary_way, bend, feather_width = .105, .165, 64, .10, .0165
    tail, tail_width, fan = .105, .0165, 5.5
    leg, lean, rise, toe = .040, 26, (.020, .050), .030
    wing_tip, gait = .055, .5
    GREY, PALE, DARK = (.45, .48, .54), (.62, .645, .69), (.10, .10, .115)

    def coat(self, s, a, head):
        neck = smooth(s, self.neck_from - .14, self.neck_from + .05) * (1 - head)
        c = mix(self.PALE, (.47, .50, .56), smooth(a, .3, -.4))
        c = mix(c, (.86, .87, .88), smooth(a, .2, .6) * smooth(s, .30, .22) * smooth(s, .06, .14))          # a white rump
        c = mix(c, (.20, .36, .32), neck * smooth(a, -1.1, .1))
        c = mix(c, (.36, .23, .34), neck * smooth(a, .1, -.7) * .9)
        return mix(c, (.27, .30, .35), head)

    def sheen(self, s, a, head):
        return smooth(s, self.neck_from - .14, self.neck_from + .05) * (1 - head)

    def flight(self, kind, i, s):
        if kind == "tail":
            return bands(s, (0, self.GREY), (.72, (.42, .45, .51)), (.80, (.12, .12, .14)), (1, (.14, .14, .16)))
        if kind == "primary":
            return bands(s, (0, (.50, .53, .58)), (.45, (.36, .38, .42)), (1, (.17, .17, .19)))
        if kind == "secondary":
            return bands(s, (0, self.PALE), (.50, self.PALE), (.60, self.DARK), (.88, self.DARK), (1, (.40, .42, .47)))
        if kind == "tertial":
            return bands(s, (0, self.PALE), (.45, self.PALE), (.55, self.DARK), (.75, self.DARK), (.85, self.PALE), (1, self.PALE))
        dark = float(i < .42)
        return bands(s, (0, self.PALE), (.45, self.PALE), (.58, mix(self.PALE, self.DARK, dark)), (.85, mix(self.PALE, self.DARK, dark)), (.93, self.PALE), (1, self.PALE))

    def coverts(self, t, u, top):
        c = full(t, self.PALE if top else (.84, .85, .87))
        return mix(c, (.50, .53, .59), smooth(t, .35, .6) * (1 if top else .3))

    def folded(self, s, v):
        c = mix(self.PALE, (.56, .59, .64), smooth(s, .0, .25) * .4)
        bar = lambda m, w: smooth(np.abs(s - m - .10 * (1 - v)), w, w * .55) * smooth(v, .92, .75)
        return mix(c, self.DARK, np.maximum(bar(.36, .060), bar(.56, .070)))


class Sparrow(Bird):
    body, width, deep, neck, neck_r, head_r = .078, .0195, 1.0, .004, .0145, .0125
    bill, bill_color, leg_color = (.0125, .0042, .10), (.13, .12, .11), (.58, .42, .36)
    eye = (.0024, (.06, .04, .03), (.10, .08, .07))
    small = 0.0040
    span, elbow, wrist, hand = .108, (.20, -.10), (.38, .05), (.56, -.02)
    secondary, primary, primary_way, bend, feather_width = .046, .062, 58, .10, .0072
    tail, tail_width, fan, fork = .056, .0068, 4, .05
    leg, lean, rise, thigh, toe = .017, 30, (.011, .0085), .42, .0135
    wing_tip, gait = .012, .5
    BROWN, BLACK, BUFF = (.46, .30, .19), (.13, .10, .085), (.70, .58, .43)

    def coat(self, s, a, head):
        belly, back = np.array((.70, .68, .64)), np.array((.50, .37, .25))
        streaks = np.sin(a * 23) * .5 + .5
        c = mix(belly, mix(back, self.BLACK, streaks * smooth(s, .25, .4) * .75), smooth(a, -.05, .35))
        c = mix(c, (.46, .44, .41), smooth(s, .32, .22) * smooth(a, 0, .4))
        crown, cheek = np.array((.42, .41, .40)), np.array((.74, .72, .68))
        h = mix(cheek, (.36, .20, .12), smooth(a, .15, .35))
        h = mix(h, crown, smooth(a, .72, .86))
        front = smooth(s, self.neck_from - .02, self.neck_from + .06)
        c = mix(c, h, np.maximum(head, front * smooth(a, -.2, .2)))
        return mix(c, (.07, .06, .055), smooth(a, -.55, -.75) * front)                                         # the black bib

    def flight(self, kind, i, s):
        return bands(s, (0, (.27, .20, .15)), (.7, (.25, .18, .14)), (1, (.36, .27, .20))) if kind != "covert" else bands(s, (0, (.22, .15, .11)), (.62, (.30, .19, .12)), (1, self.BUFF))

    def coverts(self, t, u, top):
        c = mix((.46, .24, .13), (.24, .16, .11), smooth(u, .45, .75))
        c = mix(c, (.88, .85, .79), smooth(np.abs(u - .55), .07, .02) * smooth(t, .5, .42))
        return c if top else full(t, (.62, .58, .53))

    def folded(self, s, v):
        c = mix((.45, .23, .12), (.22, .15, .11), smooth(s, .28, .40))
        c = mix(c, (.88, .85, .80), smooth(np.abs(s - .30 - .05 * v), .035, .015))
        edge = (np.sin((v * 5.0 + s * 1.2) * 6.28) * .5 + .5) ** 3
        return mix(c, self.BUFF, edge * smooth(s, .38, .5) * .75)


class Starling(Sparrow):
    body, width, deep, neck, neck_r, head_r = .108, .0255, 1.0, .010, .0175, .0135
    bill, bill_color, leg_color = (.026, .0036, .05), (.30, .26, .22), (.55, .33, .27)
    small = 0.0065
    span, elbow, wrist, hand = .178, (.18, -.09), (.36, .06), (.54, .0)
    secondary, primary, primary_way, bend, feather_width = .062, .108, 60, .06, .0098
    tail, tail_width, fan, fork = .058, .0092, 4, .02
    leg, lean, rise, thigh, toe = .027, 32, (.013, .017), .40, .020
    wing_tip = .022

    def coat(self, s, a, head):
        return mix((.09, .11, .10), (.12, .10, .15), smooth(s, .5, .7))

    def sheen(self, s, a, head):
        return np.full(np.shape(s), .7)

    def flight(self, kind, i, s):
        return bands(s, (0, (.14, .125, .115)), (.8, (.15, .13, .12)), (1, (.34, .27, .20)))

    def coverts(self, t, u, top):
        return full(t, (.12, .12, .12) if top else (.30, .26, .23))

    def folded(self, s, v):
        edge = (np.sin((v * 4.5 + s * 1.5) * 6.28) * .5 + .5) ** 4
        return mix((.10, .115, .11), (.50, .40, .28), edge * smooth(s, .2, .4) * .8)


class Magpie(Bird):
    body, width, deep, neck, neck_r, head_r = .155, .039, 1.0, .018, .024, .0195
    bill, bill_color, leg_color = (.033, .0066, .14), (.05, .05, .055), (.06, .06, .065)
    eye = (.0034, (.07, .045, .035), (.04, .04, .04))
    small = 0.0074
    span, elbow, wrist, hand = .262, (.20, -.09), (.40, .05), (.58, -.02)
    secondary, primary, primary_way, bend, feather_width, fingers = .118, .138, 60, .05, .0175, .25
    tail, tail_width, fan, fork = .235, .0165, 3.2, 0.0
    leg, lean, rise, thigh, toe = .056, 26, (.021, .027), .46, .028
    wing_tip = .010
    BLACK, WHITE = (.045, .048, .058), (.88, .88, .87)

    def coat(self, s, a, head):
        c = mix(self.WHITE, self.BLACK, np.maximum(smooth(a, .35, .5), smooth(s, self.neck_from - .13, self.neck_from - .08)))
        return mix(c, self.BLACK, np.maximum(head, smooth(s, .22, .16)))

    def flight(self, kind, i, s):
        if kind == "tail":
            return bands(s, (0, (.03, .10, .085)), (.6, (.035, .15, .11)), (.85, (.10, .07, .17)), (1, (.05, .05, .08)))
        if kind == "primary":
            return bands(s, (0, self.BLACK), (.22, self.WHITE), (.82, self.WHITE), (.90, self.BLACK), (1, self.BLACK))
        return bands(s, (0, (.04, .07, .15)), (1, (.05, .10, .22)))

    def coverts(self, t, u, top):
        return full(t, (.045, .055, .085) if top else (.06, .06, .065))

    def folded(self, s, v):
        c = mix((.045, .055, .08), (.04, .11, .24), smooth(s, .35, .55))
        return mix(c, self.WHITE, smooth(v, .60, .72) * smooth(s, .02, .10) * smooth(s, .55, .40))

    def tail_length(self, i):
        return 1 - .50 * i ** .9


class Gull(Bird):
    body, width, deep, neck, neck_r, head_r = .33, .072, .95, .055, .043, .032
    bill, leg_color = (.056, .0090, .10), (.86, .68, .16)
    eye = (.0058, (.86, .80, .50), (.75, .18, .08))
    small = 0.0112
    span, elbow, wrist, hand = .635, (.20, -.09), (.43, .075), (.62, .035)
    secondary, primary, primary_way, bend, feather_width = .148, .300, 70, .15, .029
    tail, tail_width, fan = .165, .029, 4.5
    leg, lean, rise, thigh, web, toe = .088, 14, (.040, .085), .34, True, .055
    wing_tip, tip_up = .15, .015
    MANTLE, WHITE, BLACK = (.55, .575, .61), (.93, .93, .925), (.045, .045, .05)

    def bill_at(self, k, upper):
        c = np.broadcast_to((.93, .72, .13), (len(k), 3))
        return c if upper else mix(c, (.80, .10, .05), smooth(np.abs(k - .68), .22, .10))

    def coat(self, s, a, head):
        return mix(self.WHITE, self.MANTLE, smooth(a, .45, .62) * smooth(s, .20, .27) * smooth(s, self.neck_from + .02, self.neck_from - .05))

    def flight(self, kind, i, s):
        if kind == "tail":
            return full(s, self.WHITE)
        if kind == "primary":
            start = 1.02 - .62 * float(smooth(i, .40, 1.0))
            c = mix(self.MANTLE, self.BLACK, smooth(s, start - .03, start + .03))
            c = mix(c, self.WHITE, smooth(np.abs(s - .86), .055, .035) * float(i > .85))                       # the mirror
            return mix(c, self.WHITE, smooth(s, .955, .975))
        return mix(self.MANTLE, self.WHITE, smooth(s, .84, .88)) if kind in ("secondary", "tertial") else full(s, self.MANTLE)

    def coverts(self, t, u, top):
        return mix(self.MANTLE, self.WHITE, smooth(u, .10, .02)) if top else full(t, self.WHITE)

    def folded(self, s, v):
        return mix(self.MANTLE, self.WHITE, smooth(s + .12 * (1 - v), .90, .95) + smooth(v, .06, .01))


class Swift(Bird):
    stands = False
    body, width, deep, neck, neck_r, head_r = .098, .0185, .92, .002, .0145, .0125
    bill, bill_color = (.006, .0024, .25), (.05, .05, .05)
    eye = (.0024, (.03, .025, .02), (.05, .04, .035))
    small = 0.0043
    span, elbow, wrist, hand = .192, (.09, -.05), (.17, .035), (.34, .035)
    secondary, primary, primary_way, bend, feather_width, secondaries = .040, .150, 66, .16, .0098, 7
    spread, grow = .45, 1.7
    tail, tail_width, fan, fork = .058, .0062, 2.8, .36

    def coat(self, s, a, head):
        c = mix((.155, .13, .11), (.13, .11, .095), smooth(a, -.2, .4))
        return mix(c, (.56, .52, .47), smooth(a, -.45, -.8) * smooth(s, self.neck_from - .02, self.neck_from + .05))

    def flight(self, kind, i, s):
        return bands(s, (0, (.17, .145, .125)), (1, (.115, .095, .08)))

    def coverts(self, t, u, top):
        return full(t, (.125, .105, .09) if top else (.15, .125, .105))


class Stork(Bird):
    body, width, deep, neck, neck_r, head_r = .42, .098, 1.0, .20, .036, .033
    bill, bill_color, leg_color = (.175, .0125, .02), (.80, .16, .07), (.78, .20, .11)
    eye = (.0050, (.06, .04, .035), (.05, .04, .04))
    small = 0.0161
    span, elbow, wrist, hand = .92, (.24, -.07), (.47, .06), (.64, .03)
    secondary, primary, primary_way, bend, feather_width, fingers = .30, .42, 76, .06, .044, .42
    secondaries, tail, tail_width, fan = 14, .20, .036, 4.5
    leg, lean, rise, thigh, toe = .50, 22, (.085, .235), .42, .075
    trailing, wing_tip = .42, .07
    WHITE, BLACK = (.92, .91, .885), (.05, .05, .055)

    def coat(self, s, a, head):
        c = full(s, self.WHITE)
        return mix(c, (.06, .05, .05), smooth(s, .955, .975) * smooth(np.abs(a), .75, .4))

    def flight(self, kind, i, s):
        return full(s, self.WHITE if kind == "tail" or kind == "covert" and i < .36 else self.BLACK)

    def coverts(self, t, u, top):
        return mix(self.WHITE, self.BLACK, smooth(t, .44, .50) * smooth(u, .30, .45)) if top else full(t, self.WHITE)

    def folded(self, s, v):
        return mix(self.WHITE, self.BLACK, smooth(s + .22 * (1 - v), .62, .68))


class Goose(Bird):
    body, width, deep, neck, neck_r, head_r = .44, .100, 1.0, .20, .034, .031
    bill, bill_color, leg_color = (.058, .0150, .10), (.88, .50, .24), (.82, .52, .46)
    eye = (.0050, (.10, .06, .04), (.80, .45, .25))
    small = 0.0149
    span, elbow, wrist, hand = .73, (.21, -.08), (.44, .06), (.62, .02)
    secondary, primary, primary_way, bend, feather_width, fingers = .205, .335, 70, .10, .034, .2
    secondaries, tail, tail_width, fan = 12, .14, .032, 5
    leg, lean, rise, thigh, web, toe = .085, 10, (.055, .20), .42, True, .075
    wing_tip = .07
    BROWN, PALE, DARK = (.44, .39, .335), (.66, .62, .56), (.19, .17, .155)

    def coat(self, s, a, head):
        c = mix((.60, .56, .50), (.40, .355, .305), smooth(a, -.3, .5))
        c = mix(c, (.92, .91, .89), smooth(s, .24, .15) * smooth(a, .5, .1))
        return mix(c, (.49, .44, .385), smooth(s, self.neck_from - .06, self.neck_from + .05))

    def flight(self, kind, i, s):
        if kind == "tail":
            return bands(s, (0, (.40, .37, .34)), (.80, (.36, .33, .30)), (.90, (.88, .87, .85)), (1, (.9, .89, .87)))
        if kind == "covert":
            return bands(s, (0, (.52, .51, .50)), (.85, (.50, .49, .48)), (1, (.72, .70, .66)))
        return full(s, self.DARK)

    def coverts(self, t, u, top):
        return mix((.63, .645, .66), (.50, .47, .43), smooth(u, .45, .9) * smooth(t, .5, .2)) if top else full(t, (.60, .60, .60))

    def folded(self, s, v):
        rows = (np.sin((s * 7.0 + v * .6) * 6.28) * .5 + .5) ** 5
        c = mix((.43, .38, .33), self.PALE, rows * .85)
        return mix(c, (.92, .91, .89), smooth(v, .07, .02) * smooth(s, .15, .3))


class Crane(Bird):
    body, width, deep, neck, neck_r, head_r = .46, .098, 1.0, .30, .030, .029
    bill, bill_color, leg_color = (.105, .0100, .02), (.42, .42, .34), (.12, .12, .125)
    eye = (.0050, (.62, .16, .06), (.06, .06, .065))
    small = 0.0161
    span, elbow, wrist, hand = 1.02, (.24, -.06), (.48, .05), (.66, .02)
    secondary, primary, primary_way, bend, feather_width, fingers = .30, .43, 74, .06, .044, .42
    secondaries, tail, tail_width, fan = 14, .18, .036, 4.5
    leg, lean, rise, thigh, toe = .52, 18, (.080, .36), .42, .075
    trailing, wing_tip = .44, .10
    GREY, BLACK = (.58, .60, .62), (.09, .09, .10)

    def coat(self, s, a, head):
        neck = smooth(s, self.neck_from + .02, self.neck_from + .10)
        c = mix(self.GREY, mix(self.BLACK, (.90, .90, .89), smooth(np.abs(a - .15), .75, .45)), neck)
        c = mix(c, (.90, .90, .89), head * smooth(s, .965, .93) * smooth(a, .85, .6))
        c = mix(c, self.BLACK, smooth(s, .95, .975))
        return mix(c, (.70, .12, .09), head * smooth(a, .86, .95) * smooth(s, .97, .94))

    def flight(self, kind, i, s):
        if kind == "tail":
            return bands(s, (0, self.GREY), (.7, (.40, .41, .43)), (1, self.BLACK))
        return full(s, self.GREY) if kind == "covert" and i < .45 else bands(s, (0, (.24, .25, .27)), (.25, self.BLACK), (1, self.BLACK))

    def coverts(self, t, u, top):
        return mix(self.GREY, (.20, .20, .22), smooth(t, .5, .6) * smooth(u, .25, .5)) if top else full(t, (.62, .64, .66))

    def folded(self, s, v):
        return mix(self.GREY, (.15, .15, .16), smooth(s + .15 * (1 - v), .80, .95))


SPECIES = {"pigeon": Pigeon, "sparrow": Sparrow, "starling": Starling, "magpie": Magpie, "gull": Gull, "swift": Swift, "stork": Stork, "goose": Goose, "crane": Crane}
