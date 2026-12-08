"""Pure analytic master contour port; no media/renderer dependency."""
import re, math, pathlib
def master(u,r,derivative=False):
 if u<=1: angle=2*math.pi*u-.30; omega=2*math.pi; center=15.5
 elif u>=1.08: angle=math.pi-.30-2*math.pi*(u-1.08); omega=-2*math.pi; center=35.5
 else:
  t=(u-1)/.08; q=1-t
  a=(15.5+r*math.cos(.30),15.5-r*math.sin(.30)); b=(35.5-r*math.cos(.30),15.5+r*math.sin(.30))
  d=(2*math.pi*r*math.sin(.30)*.08/3,2*math.pi*r*math.cos(.30)*.08/3)
  c=tuple(a[j]+d[j] for j in range(2)); e=tuple(b[j]-d[j] for j in range(2))
  if derivative: return tuple((3*q*q*(c[j]-a[j])+6*q*t*(e[j]-c[j])+3*t*t*(b[j]-e[j]))/.08 for j in range(2))
  return tuple(q**3*a[j]+3*q*q*t*c[j]+3*q*t*t*e[j]+t**3*b[j] for j in range(2))
 if derivative: return (-r*math.sin(angle)*omega,r*math.cos(angle)*omega)
 return (center+r*math.cos(angle),15.5+r*math.sin(angle))
