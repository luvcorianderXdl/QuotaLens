import AppKit
for n in [16,32,128,256,512] {
    for scale in 1...2 {
        let px=n*scale
        let rep=NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:px,pixelsHigh:px,bitsPerSample:8,samplesPerPixel:4,hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:0,bitsPerPixel:0)!
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current=NSGraphicsContext(bitmapImageRep:rep)!
        let c=NSGraphicsContext.current!.cgContext
        c.scaleBy(x:CGFloat(px)/1024,y:CGFloat(px)/1024)
        let bg=NSBezierPath(roundedRect:NSRect(x:72,y:72,width:880,height:880),xRadius:208,yRadius:208)
        NSGradient(starting:NSColor(srgbRed:0.17,green:0.22,blue:0.34,alpha:1),ending:NSColor(srgbRed:0.035,green:0.06,blue:0.14,alpha:1))!.draw(in:bg,angle:-65)
        for (r,angle,color) in [(293.0,331.0,NSColor(srgbRed:0.22,green:0.92,blue:0.75,alpha:1)),(165.0,240.0,NSColor(srgbRed:0.61,green:0.55,blue:1,alpha:1))]{
            let arc=NSBezierPath()
            arc.appendArc(withCenter:NSPoint(x:512,y:512),radius:r,startAngle:angle,endAngle:5,clockwise:true)
            arc.lineWidth=83;arc.lineCapStyle = .round;color.setStroke();arc.stroke()
        }
        let line=NSBezierPath()
        line.move(to:NSPoint(x:519,y:500));line.line(to:NSPoint(x:767,y:260))
        line.lineWidth=84;line.lineCapStyle = .round;NSColor.white.setStroke();line.stroke()
        NSGraphicsContext.restoreGraphicsState()
        let suffix=scale==1 ? "" : "@2x"
        try rep.representation(using:.png,properties:[:])!.write(to:URL(fileURLWithPath:CommandLine.arguments[1]+"/icon_\(n)x\(n)"+suffix+".png"))
    }
}
