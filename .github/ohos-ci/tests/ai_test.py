"""Host unit test of the optional VPE input mapping and failure repack."""
from pathlib import Path
import sys,json,tempfile,subprocess
src=(Path(sys.argv[1])/json.loads(Path(__file__).with_name('paths.json').read_text())['gen']).read_text()
assert 'AiHdrSourceSpace(image_pixelmap->color_space_)' in src
assert 'AiHdrSourceSpace(pixelmap->color_space_)' in src
assert 'if (!pack_sdr && image_pixelmap->pixel_format_ != expected_pixel_format)' in src
code='''
#include <cassert>
#include <cstring>
#include <algorithm>
#include <cstdint>
#include <cstddef>
enum ColorSpaceName { SRGB=4, LAST=25 };
'''+src[src.index('ColorSpaceName AiHdrSourceSpace'):src.index('struct OhosDecodingOptionsDeleter')]+'''
int main(){
 assert(AiHdrSourceSpace(0)==SRGB);
 for(unsigned i=1;i<=25;++i)assert(unsigned(AiHdrSourceSpace(i))==i);
 for(bool limited:{true,false})for(unsigned a=0;a<=255;++a){
  for(unsigned v=0;v<=a;++v){
   uint8_t p[12]={uint8_t(v),0,uint8_t(a),uint8_t(a),73,0,0,0,16,235,0,255};
   PackSdrFallback(p,8,1,2,limited);
   uint32_t x,z;std::memcpy(&x,p,4);std::memcpy(&z,p+8,4);
   auto alpha=(a+42)/85;
   auto ref=[&](unsigned n){return a?unsigned(0.5+double(n)/a*(limited?1020:1023)*alpha/3):0u;};
   assert((x>>30)==alpha && (x&1023)==ref(v) && ((x>>10)&1023)==0);
   assert(((x>>20)&1023)==ref(a) && p[4]==73);
   assert((z&1023)==64 && ((z>>10)&1023)==(limited?940:943));
  }
 }
}'''
with tempfile.TemporaryDirectory() as d:
 subprocess.run(['g++','-x','c++','-std=c++17','-o',d+'/test','-'],input=code,text=True,check=True)
 subprocess.run([d+'/test'],check=True)
print('PASS source tags, 65792 premul samples, full/limited endpoints and padded rows')
