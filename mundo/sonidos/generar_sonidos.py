"""Genera por síntesis los efectos de mundo/sonidos (rayo, fuego, veneno, golpes, ambiente...).

Uso:  python3 mundo/sonidos/generar_sonidos.py
Solo necesita numpy. Los bucles de ambiente se cierran con un fundido cruzado para que no se oiga el corte.
"""
import os
import wave

import numpy as np

SR = 44100
OUT = os.path.dirname(os.path.abspath(__file__))
rng = np.random.default_rng(1304)


def t(dur):
	return np.arange(int(SR * dur)) / SR


def noise(dur):
	return rng.uniform(-1.0, 1.0, int(SR * dur))


def lowpass(x, cutoff):
	"""Filtro de un polo; cutoff puede ser un número o un arreglo por muestra."""
	c = np.broadcast_to(np.asarray(cutoff, dtype=float), x.shape)
	a = 1.0 - np.exp(-2.0 * np.pi * c / SR)
	y = np.empty_like(x)
	acc = 0.0
	for i in range(len(x)):
		acc += a[i] * (x[i] - acc)
		y[i] = acc
	return y


def highpass(x, cutoff):
	return x - lowpass(x, cutoff)


def band(x, lo, hi):
	return lowpass(highpass(x, lo), hi)


def env(dur, attack, decay):
	tt = t(dur)
	e = np.minimum(tt / max(attack, 1e-4), 1.0) * np.exp(-np.maximum(tt - attack, 0.0) * decay)
	return e


def fade_out(x, sec=0.03):
	n = min(len(x), int(SR * sec))
	x[-n:] *= np.linspace(1.0, 0.0, n)
	return x


def sweep(dur, f0, f1, curve=1.0):
	tt = t(dur)
	f = f0 + (f1 - f0) * (tt / dur) ** curve
	return np.sin(2 * np.pi * np.cumsum(f) / SR)


def save(name, x, peak=0.89):
	x = np.asarray(x, dtype=float)
	x = x - np.mean(x)
	x = x / (np.max(np.abs(x)) + 1e-9) * peak
	data = (x * 32767).astype("<i2").tobytes()
	with wave.open(os.path.join(OUT, name + ".wav"), "wb") as w:
		w.setnchannels(1)
		w.setsampwidth(2)
		w.setframerate(SR)
		w.writeframes(data)
	print(f"{name}.wav  {len(x) / SR:.2f}s")


def loop(x, cross=1.0):
	"""Cierra el bucle mezclando el final sobre el principio."""
	n = int(SR * cross)
	head, body, tail = x[:n], x[n:-n], x[-n:]
	k = np.linspace(0.0, 1.0, n)
	return np.concatenate([tail * (1 - k) + head * k, body])


def crackles(dur, rate, length=0.004, seed_amp=1.0):
	out = np.zeros(int(SR * dur))
	count = int(dur * rate)
	for _ in range(count):
		p = rng.integers(0, len(out) - int(SR * length) - 1)
		m = int(SR * length * rng.uniform(0.4, 1.6))
		out[p:p + m] += rng.uniform(-1, 1, m) * np.exp(-np.linspace(0, 6, m)) * rng.uniform(0.2, 1.0) * seed_amp
	return out


# --- Rayo: chasquido seco + crepitar eléctrico + retumbo grave ----------------------------
def rayo():
	d = 2.2
	crack = highpass(noise(d), 1800) * env(d, 0.001, 22)
	buzz_t = t(d)
	buzz = np.sign(np.sin(2 * np.pi * 95 * buzz_t)) * 0.35 * env(d, 0.002, 7) * (0.6 + 0.4 * rng.uniform(0, 1, len(buzz_t)))
	crk = crackles(d, 140) * env(d, 0.001, 4.5)
	rumble = lowpass(lowpass(noise(d), 140), 90) * env(d, 0.06, 1.6) * 9.0
	return fade_out(crack * 1.3 + band(buzz, 200, 4000) + crk * 0.9 + rumble)


# --- Chispa: descarga corta para golpes eléctricos y electrocutado --------------------------
def chispa():
	d = 0.45
	tt = t(d)
	saw = ((tt * 140) % 1.0) * 2 - 1
	mod = (rng.uniform(0, 1, len(tt)) > 0.55).astype(float)
	z = band(saw * mod + noise(d) * 0.4, 700, 7000) * env(d, 0.002, 9)
	return fade_out(z + crackles(d, 120) * env(d, 0.001, 8) * 0.8)


# --- Fuego: soplido que crece y se apaga con chasquidos de brasas --------------------------
def fuego():
	d = 1.4
	tt = t(d)
	cut = 300 + 2600 * np.exp(-((tt - 0.22) ** 2) / 0.03)
	roar = lowpass(noise(d), cut) * env(d, 0.12, 2.4) * 2.2
	low = lowpass(noise(d), 120) * env(d, 0.05, 2.0) * 5.0
	return fade_out(roar + low + crackles(d, 70, 0.003) * env(d, 0.05, 2.2) * 0.7)


# --- Explosión de fuego: estallido grave para frascos y anillos de fuego --------------------
def explosion():
	d = 1.6
	tt = t(d)
	boom = np.sin(2 * np.pi * np.cumsum(30 + 90 * np.exp(-tt * 9)) / SR) * env(d, 0.003, 3.2)
	body = lowpass(noise(d), 700 * np.exp(-tt * 2.5) + 120) * env(d, 0.003, 3.0) * 2.5
	return fade_out(boom * 1.4 + body + crackles(d, 90) * env(d, 0.01, 3) * 0.5)


# --- Veneno: burbujeo viscoso + siseo ácido -------------------------------------------------
def veneno():
	d = 1.1
	out = np.zeros(int(SR * d))
	for _ in range(26):
		p = rng.integers(0, int(SR * 0.85))
		bd = rng.uniform(0.04, 0.09)
		bt = t(bd)
		f0 = rng.uniform(220, 520)
		b = np.sin(2 * np.pi * np.cumsum(f0 * (1 + 1.6 * bt / bd)) / SR) * np.sin(np.pi * bt / bd) ** 2
		out[p:p + len(b)] += b * rng.uniform(0.3, 1.0)
	hiss = band(noise(d), 2500, 9000) * env(d, 0.08, 2.6) * 0.35
	return fade_out(out * env(d, 0.01, 1.6) + hiss)


# --- Chapoteo ácido: frasco o charco al caer -----------------------------------------------
def chapoteo():
	d = 0.75
	splash = band(noise(d), 400, 5000) * env(d, 0.002, 10)
	gl = veneno()[: int(SR * d)] * np.linspace(0.2, 0.8, int(SR * d))
	glass = sum(np.sin(2 * np.pi * f * t(d)) * env(d, 0.001, 18) for f in (2400, 3900, 5600)) * 0.18
	return fade_out(splash * 1.4 + gl * 0.6 + glass)


# --- Golpe pesado sobre el jugador o el enemigo ---------------------------------------------
def golpe():
	d = 0.35
	tt = t(d)
	thump = np.sin(2 * np.pi * np.cumsum(55 + 160 * np.exp(-tt * 40)) / SR) * env(d, 0.001, 14)
	click = highpass(noise(d), 1500) * env(d, 0.0005, 80) * 0.5
	return fade_out(thump + lowpass(noise(d), 900) * env(d, 0.001, 25) * 0.6 + click)


# --- Zarpazo / tajo de un enemigo: silbido rápido -------------------------------------------
def zarpazo():
	d = 0.4
	tt = t(d)
	cut = 500 + 4500 * np.sin(np.pi * np.clip(tt / 0.28, 0, 1))
	w = lowpass(highpass(noise(d), 300), cut) * np.sin(np.pi * np.clip(tt / 0.3, 0, 1)) ** 1.5
	return fade_out(w)


# --- Disparo de energía de los enemigos y del revólver --------------------------------------
def disparo():
	d = 0.32
	z = sweep(d, 1500, 240, 0.5) * env(d, 0.001, 11)
	z2 = sweep(d, 2300, 400, 0.5) * env(d, 0.001, 14) * 0.4
	return fade_out(z + z2 + highpass(noise(d), 3000) * env(d, 0.0005, 60) * 0.3)


# --- Carga de hechizo: brillo que sube ------------------------------------------------------
def carga():
	d = 0.9
	tt = t(d)
	e = np.minimum(tt / 0.75, 1.0) ** 2 * np.minimum((d - tt) / 0.1, 1.0)
	s = sum(sweep(d, f, f * 2.2, 1.6) / (i + 1) for i, f in enumerate((220, 331, 440, 662)))
	return fade_out(s * e * (0.75 + 0.25 * np.sin(2 * np.pi * 14 * tt)) + band(noise(d), 3000, 9000) * e * 0.15)


# --- Rugido de jefe / gruñido de enemigo ---------------------------------------------------
def rugido(base=70, d=1.5):
	tt = t(d)
	vib = 1 + 0.05 * np.sin(2 * np.pi * 7 * tt) + 0.03 * rng.uniform(-1, 1, len(tt))
	f = base * (1 + 0.35 * np.sin(np.pi * np.clip(tt / d, 0, 1))) * vib
	ph = np.cumsum(f) / SR
	saw = 2 * (ph % 1.0) - 1
	growl = band(saw, 90, 1600) + band(noise(d), 200, 1200) * 0.5
	a = np.minimum(tt / 0.15, 1.0) * np.minimum((d - tt) / 0.45, 1.0)
	return fade_out(growl * a * (0.7 + 0.3 * np.abs(np.sin(2 * np.pi * 23 * tt))))


# --- Muerte de enemigo: chispazo y apagado digital ------------------------------------------
def muerte():
	d = 1.1
	tt = t(d)
	down = sweep(d, 900, 60, 0.6) * env(d, 0.002, 2.6)
	gl = np.sign(np.sin(2 * np.pi * 40 * tt)) * band(noise(d), 500, 5000) * env(d, 0.002, 4)
	thud = np.pad(golpe(), (0, len(tt) - int(SR * 0.35)))
	return fade_out(down * 0.8 + gl * 0.6 + thud * 0.9)


# --- Papeles / libros volando --------------------------------------------------------------
def papeles():
	d = 0.7
	flutter = band(noise(d), 1500, 7000) * (0.5 + 0.5 * np.abs(np.sin(2 * np.pi * 18 * t(d))))
	return fade_out(flutter * np.sin(np.pi * t(d) / d) ** 1.2)


# --- Ambiente: viento del campus en bucle --------------------------------------------------
def viento():
	d = 21.0
	tt = t(d)
	base = lowpass(lowpass(noise(d), 380), 260) * 6
	gust = 0.55 + 0.45 * np.sin(2 * np.pi * tt / 7.0) * np.sin(2 * np.pi * tt / 3.1 + 1.0)
	whistle_cut = 700 + 500 * np.sin(2 * np.pi * tt / 5.3)
	whistle = lowpass(highpass(noise(d), 500), whistle_cut) * 0.25
	return loop(base * gust + whistle * gust ** 2, 1.0)


# --- Ambiente: lluvia constante en bucle ---------------------------------------------------
def lluvia():
	d = 13.0
	hiss = band(noise(d), 900, 8000) * 0.5
	body = lowpass(noise(d), 600) * 1.2
	drops = crackles(d, 900, 0.0025) * 0.45
	return loop(hiss + body + band(drops, 1200, 9000), 1.0)


# --- Ambiente: zumbido lejano y grave de la ciudad / campus abandonado -------------------
def zumbido():
	d = 16.0
	tt = t(d)
	hum = sum(np.sin(2 * np.pi * f * tt + i) / (i + 1) for i, f in enumerate((55, 110, 165.5, 220.25)))
	hum *= 0.6 + 0.4 * np.sin(2 * np.pi * tt / 8.0)
	air = lowpass(noise(d), 200) * 3
	return loop(hum * 0.25 + air, 1.0)


if __name__ == "__main__":
	save("rayo", rayo())
	save("chispa", chispa())
	save("fuego", fuego())
	save("explosion", explosion())
	save("veneno", veneno())
	save("chapoteo", chapoteo())
	save("golpe", golpe())
	save("zarpazo", zarpazo())
	save("disparo", disparo())
	save("carga", carga())
	save("rugido", rugido())
	save("grunido", rugido(140, 0.8))
	save("muerte", muerte())
	save("papeles", papeles())
	save("viento", viento(), 0.7)
	save("lluvia", lluvia(), 0.7)
	save("zumbido", zumbido(), 0.6)
