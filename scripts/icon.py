# Zeichnet Resources/AppIcon.png (1024 px). Aufruf: python3 scripts/icon.py
import cairocffi as c, math
S=1024; s=c.ImageSurface(c.FORMAT_ARGB32,S,S); x=c.Context(s)
def rr(X,Y,W,H,R):
    x.new_sub_path()
    for cx,cy,a in((X+W-R,Y+R,-90),(X+W-R,Y+H-R,0),(X+R,Y+H-R,90),(X+R,Y+R,180)): x.arc(cx,cy,R,math.radians(a),math.radians(a+90))
    x.close_path()
def fill(a,b,y0,y1):
    g=c.LinearGradient(0,y0,0,y1); g.add_color_stop_rgb(0,*a); g.add_color_stop_rgb(1,*b); x.set_source(g); x.fill()
rr(100,100,824,824,186); fill((.17,.19,.23),(.07,.08,.10),100,924)
rr(196,270,632,420,40); fill((.98,.98,.99),(.80,.83,.88),270,690)
rr(222,296,580,368,20); fill((1.0,.55,.20),(.93,.27,.22),296,664)
x.save(); rr(222,296,580,368,20); x.clip()
for r,a in((250,.16),(178,.26),(110,.45)):
    x.arc(560,500,r,0,2*math.pi); x.set_source_rgba(1,1,1,a); x.set_line_width(20); x.stroke()
x.arc(560,500,54,0,2*math.pi); x.set_source_rgb(1,1,1); x.fill(); x.restore()
x.move_to(404,690); x.line_to(620,690); x.line_to(668,776); x.line_to(356,776); x.close_path(); fill((.70,.73,.79),(.50,.53,.60),690,776)
s.write_to_png('Resources/AppIcon.png')
