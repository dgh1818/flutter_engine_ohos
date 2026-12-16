"""Execute the GLSL conversion tail as an ES 3.1 compute shader on surfaceless Mesa."""
import ctypes as c, os
import numpy as np
os.environ.update(EGL_PLATFORM='surfaceless',LIBGL_ALWAYS_SOFTWARE='1')
egl=c.CDLL('libEGL.so.1')
gl=c.CDLL('libGLESv2.so.2')
I,P,S=c.c_int,c.c_void_p,c.c_char_p
def call(lib,name,ret,args,*values):
 f=getattr(lib,name)
 f.restype=ret
 f.argtypes=args
 return f(*values)
d=call(egl,'eglGetDisplay',P,[P],None)
assert call(egl,'eglInitialize',I,[P,P,P],d,None,None)
attrs=(I*3)(0x3098,3,0x3038)
ctx=call(egl,'eglCreateContext',P,[P,P,P,P],d,None,None,attrs)
assert ctx and call(egl,'eglMakeCurrent',I,[P]*4,d,None,None,ctx)
print(call(gl,'glGetString',S,[I],0x1F01).decode())
def run(source,rows):
 a=np.ascontiguousarray(rows,dtype=np.float32)
 sh=gl.glCreateShader(0x91B9)
 gl.glShaderSource(sh,1,c.byref(S(source.encode())),None)
 gl.glCompileShader(sh)
 prog=gl.glCreateProgram()
 gl.glAttachShader(prog,sh)
 gl.glLinkProgram(prog)
 for obj,kind,flag in [(sh,'Shader',0x8B81),(prog,'Program',0x8B82)]:
  ok=I()
  getattr(gl,'glGet'+kind+'iv')(obj,flag,c.byref(ok))
  if not ok.value:
   buf=c.create_string_buffer(8192)
   getattr(gl,'glGet'+kind+'InfoLog')(obj,len(buf),None,buf)
   raise ValueError(buf.value)
 gl.glUseProgram(prog)
 b=I()
 gl.glGenBuffers(1,c.byref(b))
 t=0x90D2
 gl.glBindBuffer(t,b)
 gl.glBufferData(t,a.nbytes,P(a.ctypes.data),0x88E8)
 gl.glBindBufferBase(t,0,b)
 gl.glDispatchCompute(len(a),1,1)
 gl.glMemoryBarrier(0x200)
 ptr=call(gl,'glMapBufferRange',P,[I,c.c_ssize_t,c.c_ssize_t,I],t,0,a.nbytes,1)
 assert ptr
 result=np.frombuffer(c.string_at(ptr,a.nbytes),np.float32).reshape(a.shape)[:,:4].copy()
 gl.glUnmapBuffer(t)
 gl.glDeleteBuffers(1,c.byref(b))
 gl.glDeleteProgram(prog)
 gl.glDeleteShader(sh)
 assert gl.glGetError()==0
 return result
