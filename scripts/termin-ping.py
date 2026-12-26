"""Termin-Ping, vollständig selbst berechnet (26.12.2026): zwei Sinustöne E6 und E7, abklingend, mit zwei leiseren Echos. Keine Aufnahme, kein fremdes Material.
Aufruf: python3 scripts/termin-ping.py Resources/Termin.wav  (44,1 kHz, 16 Bit, mono, 2 s)"""
import sys, wave, numpy as np
SR0=44100; E6=440*2**(19/12)
def ping_eigen(sr=SR0,dauer=2.0):
    t=np.arange(int(sr*dauer))/sr
    s=lambda T:np.where(T>=0,(np.sin(2*np.pi*E6*T)*np.exp(-T/.156)+.115*np.sin(4*np.pi*E6*T)*np.exp(-T/.072))*np.clip(T/.003,0,1),0)
    y=s(t)+.32*s(t-.35)+.10*s(t-.75); y*=np.clip((dauer-.3-t)/.2,0,1); return .5*y/np.abs(y).max()
if __name__=='__main__':
    with wave.open(sys.argv[1],'wb') as w: w.setnchannels(1); w.setsampwidth(2); w.setframerate(SR0); w.writeframes((ping_eigen()*32767).astype('<i2').tobytes())
