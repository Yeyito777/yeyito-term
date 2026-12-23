// casc STYLE(0 regular 1 bold 2 italic 3 both) EMOJI(0/1) FROM TO STEP: which font CoreText gives each character, as macos/renderer.m layoutRune
#import <CoreText/CoreText.h>
#import <Foundation/Foundation.h>
#include <stdio.h>
#include <stdlib.h>
int main(int c, char **v) { @autoreleasepool {
  NSString *dir=@"/System/Applications/Utilities/Terminal.app/Contents/Resources/Fonts";
  for (NSString *f in [NSFileManager.defaultManager contentsOfDirectoryAtPath:dir error:nil]) if ([f hasSuffix:@"otf"])
    CTFontManagerRegisterFontsForURL((__bridge CFURLRef)[NSURL fileURLWithPath:[dir stringByAppendingPathComponent:f]], kCTFontManagerScopeProcess, NULL);
  CTFontRef font=CTFontCreateWithName(CFSTR("SFMono-Regular"),28,NULL); int st=atoi(v[1]), emo=atoi(v[2]);
  CTFontSymbolicTraits t[4]={0,kCTFontBoldTrait,kCTFontItalicTrait,kCTFontBoldTrait|kCTFontItalicTrait};
  if (st) font=CTFontCreateCopyWithSymbolicTraits(font,28,NULL,t[st],t[st]);
  NSDictionary *at=@{(__bridge NSString*)kCTFontAttributeName:(__bridge id)font,(__bridge NSString*)kCTLigatureAttributeName:@0};
  NSCharacterSet *no=NSCharacterSet.illegalCharacterSet; NSMutableDictionary *seen=[NSMutableDictionary new];
  int step=strtol(v[5],0,0);
  for (uint32_t u=strtol(v[3],0,0);u<strtol(v[4],0,0);u+=step) { if ((u>=0xd800&&u<0xe000)||[no longCharacterIsMember:u]) continue; @autoreleasepool {
    UniChar ch[3]; int n=0; if (u<0x10000) ch[n++]=u; else { ch[n++]=0xd800+((u-0x10000)>>10); ch[n++]=0xdc00+((u-0x10000)&0x3ff); } int base=n; if (emo) ch[n++]=0xfe0f;
    CTLineRef l=CTLineCreateWithAttributedString((__bridge CFAttributedStringRef)[[NSAttributedString alloc] initWithString:[NSString stringWithCharacters:ch length:n] attributes:at]);
    NSArray *runs=(__bridge NSArray*)CTLineGetGlyphRuns(l); printf("%x",u);
    for (id ro in runs) { CTRunRef r=(__bridge CTRunRef)ro; CTFontRef f=(__bridge CTFontRef)((__bridge NSDictionary*)CTRunGetAttributes(r))[(__bridge NSString*)kCTFontAttributeName];
      NSString *ps=CFBridgingRelease(CTFontCopyPostScriptName(f)); if (!seen[ps]) { NSURL *url=CFBridgingRelease(CTFontCopyAttribute(f,kCTFontURLAttribute)); seen[ps]=url.path?:@"?"; CGAffineTransform m=CTFontGetMatrix(f); fprintf(stderr,"%s\t%s\t%s\tsize %g upem %u asc %g mat %g %g\n",ps.UTF8String,[seen[ps] UTF8String],url.fragment.UTF8String?:"",CTFontGetSize(f),CTFontGetUnitsPerEm(f),CTFontGetAscent(f),m.a,m.c); }
      CGGlyph cm[2]={0,0}; CTFontGetGlyphsForCharacters(f,ch,cm,base);
      CFIndex k=CTRunGetGlyphCount(r); CGGlyph g[64]; CGPoint p[64]; if(k>64)k=64; CTRunGetGlyphs(r,CFRangeMake(0,k),g); CTRunGetPositions(r,CFRangeMake(0,k),p);
      printf(" %s%s",ps.UTF8String,k==1&&g[0]==cm[0]?"":"!"); if(!(k==1&&g[0]==cm[0])) printf("(cmap %d)",cm[0]); for(int i=0;i<k;i++) if (k>1||g[i]!=cm[0]||p[i].x||p[i].y) printf(" %d@%.3f,%.3f",g[i],p[i].x,p[i].y);
    } printf("\n"); CFRelease(l); } } } return 0; }
