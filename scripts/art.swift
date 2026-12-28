import AppKit

// Draw the launch landscape and the folded-film app mark at packaging time.
// Only the compressed still, mark and Mac icon set ship with the app.
let output = URL(fileURLWithPath:CommandLine.arguments[1])
var seed: UInt64 = 734001
func unit() -> Double {
    seed = seed &* 6364136223846793005 &+ 1442695040888963407
    return Double(seed >> 32) / 4294967296.0
}
func rgb(_ code: Int,_ alpha:Double = 1) -> NSColor {
    NSColor(srgbRed:Double(code>>16)/255,green:Double((code>>8)&255)/255,blue:Double(code&255)/255,alpha:alpha)
}
func art(_ width: Int, _ height: Int, _ paint: ()->Void) -> NSBitmapImageRep {
    func rgba(bits: Int) -> NSBitmapImageRep {
        NSBitmapImageRep(bitmapDataPlanes:nil, pixelsWide:width, pixelsHigh:height,
                         bitsPerSample:bits, samplesPerPixel:4, hasAlpha:true,
                         isPlanar:false, colorSpaceName:.deviceRGB,
                         bytesPerRow:width*bits/2, bitsPerPixel:bits*4)!
    }
    // Compositing gradients at 8 bits adds fresh dither with each layer.
    // Blend at 16 bits and round once so flat runs compress well in the PNGs.
    let image = rgba(bits:16)
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep:image)
    let ctx = NSGraphicsContext.current!.cgContext
    ctx.translateBy(x:0,y:Double(height))
    ctx.scaleBy(x:Double(width)/1000,y:Double(-width)/1000)
    paint()
    NSGraphicsContext.restoreGraphicsState()
    let result = rgba(bits:8)
    let pixels = result.bitmapData!
    withExtendedLifetime(image) {
        let source = UnsafeRawPointer(image.bitmapData!).assumingMemoryBound(to:UInt16.self)
        for i in 0..<(width*height*4) {
            pixels[i] = UInt8((Int(source[i]) + 128) / 257)
        }
    }
    return result
}
func gradient(_ path:NSBezierPath, _ colors:[NSColor], _ angle:CGFloat = 90) {
    NSGradient(colors:colors)!.draw(in:path,angle:angle)
}
func ellipse(_ x:Double,_ y:Double,_ r:Double, _ c:NSColor) {
    c.setFill()
    NSBezierPath(ovalIn:NSRect(x:x-r,y:y-r,width:2*r,height:2*r)).fill()
}
func glow(_ x:Double,_ y:Double,_ r:Double,_ color:NSColor) {
    NSGradient(starting:color,ending:color.withAlphaComponent(0))!.draw(fromCenter:NSPoint(x:x,y:y),radius:0,toCenter:NSPoint(x:x,y:y),radius:r,options:[])
}
func peak(_ points:[(Double,Double)], _ top:Int, _ bottom:Int, _ detail:Double, _ trees:Bool = false) {
    var row = [Double]()
    func ridge(_ a:Double,_ b:Double,_ n:Int) {
        if n < 2 { row.append(a);return }
        let h = (a+b)/2 + detail*pow(Double(n),0.63)*(unit()-0.5)
        ridge(a,h,n/2)
        ridge(h,b,n-n/2)
    }
    for n in 1..<points.count {
        ridge(points[n-1].1,points[n].1,Int((points[n].0-points[n-1].0)*2))
    }
    let edge=NSBezierPath()
    edge.move(to:NSPoint(x:0,y:650))
    for i in row.indices {
        let x=Double(i)/2,y=row[i]
        edge.line(to:NSPoint(x:x,y:y))
        if trees && unit()<0.35 {
            let h = (unit()*12+2)*(1+max(0,(x-880)/44))
            edge.line(to:NSPoint(x:x-0.11*h,y:y))
            for j in 1...5 {
                let b=Double(j)/5
                edge.line(to:NSPoint(x:x-h*(1-b)*0.11,y:y-b*h+h*0.08))
                edge.line(to:NSPoint(x:x-h*(1-b)*0.17,y:y-b*h+h*0.13))
            }
            edge.line(to:NSPoint(x:x,y:y-h))
            for j in (1...5).reversed() {
                let b=Double(j)/5
                edge.line(to:NSPoint(x:x+h*(1-b)*0.17,y:y-b*h+h*0.13))
                edge.line(to:NSPoint(x:x+h*(1-b)*0.11,y:y-b*h+h*0.08))
            }
            edge.line(to:NSPoint(x:x+h*0.11,y:y))
        }
    }
    edge.line(to:NSPoint(x:1000,y:650))
    edge.close()
    gradient(edge,[rgb(top),rgb(bottom)])
}
let sky=art(2000,1200) {
    let bounds=NSBezierPath(rect:NSRect(x:0,y:0,width:1000,height:600))
    gradient(bounds,[rgb(0x15152f),rgb(0x52304d),rgb(0xcf5962),rgb(0xff995e),rgb(0x351e48),rgb(0x121321)])
    glow(739,310,371,rgb(0xff7436,0.89))
    glow(738,298,198,rgb(0xffbd58,0.84))
    for _ in 0...280 {
        let x=unit()*1000,y=unit()*215
        ellipse(x,y,unit()*0.67+0.09,rgb(0xffefdf,unit()*0.76*(1-y/220)))
    }
    glow(744,286,99,rgb(0xffe49c,0.8))
    gradient(NSBezierPath(ovalIn:NSRect(x:685,y:230,width:118,height:118)),[rgb(0xfffee3),rgb(0xffd688)])
    for _ in 0...32 {
        let x=430+unit()*640, y=130+unit()*215, w=18+unit()*165
        let cloud=NSBezierPath()
        cloud.move(to:.init(x:x-w,y:y))
        for k in 0...14 {
            let a=Double(k)/14
            cloud.line(to:.init(x:x-w+a*w*2,y:y-(unit()*3+0.4)*sin(a*Double.pi)))
        }
        cloud.close()
        rgb(0xffb89a,unit()*0.19).setFill()
        cloud.fill()
    }
    peak([(0,235),(400,306),(530,285),(608,333),(630,322),(712,355),(772,329),(845,345),(936,266),(1000,288)],0xd26356,0xf79e70,1.1)
    peak([(0,210),(315,286),(408,328),(500,301),(560,331),(610,350),(670,361),(751,386),(826,344),(888,298),(936,334),(1000,270)],0x993d51,0xff8850,1.65)
    peak([(0,209),(160,252),(286,346),(432,306),(525,362),(571,369),(705,415),(790,370),(879,350),(904,320),(976,295),(1000,305)],0x622843,0xe96151,0.78)
    peak([(0,242),(265,327),(401,338),(550,395),(645,424),(740,404),(850,355),(888,370),(963,310),(1000,305)],0x39223c,0xb44752,0.87)
    peak([(0,265),(352,371),(431,359),(506,389),(602,410),(689,454),(789,430),(832,423),(923,380),(1000,340)],0x231b36,0x82334f,0.72,true)
    peak([(0,250),(153,354),(251,335),(375,391),(479,427),(567,436),(721,498),(836,514),(923,547),(1000,490)],0x191629,0x36213f,0.95,true)
    peak([(0,450),(157,494),(401,522),(580,529),(709,490),(777,484),(830,468),(915,411),(1000,393)],0x141426,0x10101d,0.72,true)
    gradient(bounds,[rgb(0x0c0c19,0.88),rgb(0x0f0e1f,0.66),rgb(0x0f0e1f,0.08),rgb(0x0f0e1f,0)],0)
    gradient(bounds,[rgb(0x0c0d17,0),rgb(0x0c0d17,0),rgb(0x0c0d17,0.02),rgb(0x0c0d17,0.72)])
    for (x,y,k) in [(607.0,232.0,0.75),(625,216,1),(648,228,0.5),(639,242,0.4),(661,214,0.33)] {
        let wing=NSBezierPath()
        wing.move(to:.init(x:x-10*k,y:y-4*k))
        wing.curve(to:.init(x:x,y:y),controlPoint1:.init(x:x-6*k,y:y-5*k),controlPoint2:.init(x:x-2*k,y:y-3*k))
        wing.curve(to:.init(x:x+9*k,y:y-6*k),controlPoint1:.init(x:x+1*k,y:y-5*k),controlPoint2:.init(x:x+5*k,y:y-6*k))
        wing.line(to:.init(x:x,y:y+2*k));wing.close()
        rgb(0x301b35,0.87).setFill();wing.fill()
    }
}
// A single step of seeded grain keeps the sky smooth through JPEG encoding.
let bytes = sky.bitmapData!
for i in 0..<(sky.pixelsWide*sky.pixelsHigh) {
    let shade = Int(unit()*3)-1
    for j in 0..<3 { bytes[4*i+j]=UInt8(clamping:Int(bytes[4*i+j])+shade) }
}
try sky.representation(using:.jpeg,properties:[.compressionFactor:0.82])!.write(to:output.appendingPathComponent("Dusk.jpg"))
func mark() {
    let p=NSBezierPath()
    p.move(to:.init(x:310,y:240))
    p.curve(to:.init(x:406,y:185),controlPoint1:.init(x:310,y:182),controlPoint2:.init(x:357,y:158))
    p.line(to:.init(x:842,y:446))
    p.curve(to:.init(x:842,y:554),controlPoint1:.init(x:887,y:474),controlPoint2:.init(x:887,y:526))
    p.line(to:.init(x:406,y:815))
    p.curve(to:.init(x:306,y:757),controlPoint1:.init(x:355,y:845),controlPoint2:.init(x:306,y:818))
    p.line(to:.init(x:306,y:653))
    p.line(to:.init(x:562,y:500))
    p.line(to:.init(x:310,y:347))
    p.close()
    gradient(p,[rgb(0xffdf95),rgb(0xff8749),rgb(0xff414c),rgb(0xc91e5a)],100)
    let a=NSBezierPath()
    a.move(to:.init(x:155,y:328))
    a.curve(to:.init(x:201,y:301),controlPoint1:.init(x:155,y:302),controlPoint2:.init(x:180,y:288))
    a.line(to:.init(x:476,y:468))
    a.curve(to:.init(x:476,y:532),controlPoint1:.init(x:502,y:485),controlPoint2:.init(x:502,y:515))
    a.line(to:.init(x:201,y:699))
    a.curve(to:.init(x:155,y:672),controlPoint1:.init(x:180,y:712),controlPoint2:.init(x:155,y:698))
    a.close()
    gradient(a,[rgb(0xffebb6),rgb(0xff9561),rgb(0xff5550)],75)
}
let iconset=output.appendingPathComponent("Ember.iconset")
try FileManager.default.createDirectory(at:iconset,withIntermediateDirectories:true)
for size in [16,32,128,256,512] {
    for scale in [1,2] {
        let im=art(size*scale,size*scale) {
            let base=NSBezierPath(roundedRect:NSRect(x:65,y:65,width:870,height:870),xRadius:198,yRadius:198)
            gradient(base,[rgb(0x462939),rgb(0x170f21),rgb(0x0e0b18)])
            rgb(0xffffff,0.17).setStroke();base.lineWidth=3;base.stroke()
            glow(486,465,373,rgb(0xfe3928,0.22))
            let ctx=NSGraphicsContext.current!.cgContext
            ctx.translateBy(x:76,y:95)
            ctx.scaleBy(x:0.81,y:0.81)
            mark()
        }
        let name="icon_\(size)x\(size)"+(scale==2 ? "@2x":"")+".png"
        try im.representation(using:.png,properties:[:])!.write(to:iconset.appendingPathComponent(name))
    }
}
try art(256,256,mark).representation(using:.png,properties:[:])!.write(to:output.appendingPathComponent("Mark.png"))
