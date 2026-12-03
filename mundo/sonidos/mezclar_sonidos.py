"""Construye los efectos de mundo/sonidos a partir de grabaciones reales de BigSoundBank.com
(Joseph Sardin, licencia CC0: https://bigsoundbank.com/licenses.html).

Uso:  python3 mundo/sonidos/mezclar_sonidos.py [carpeta_cache]
Descarga cada grabación una vez (FLAC o WAV) a la carpeta de caché, la convierte con ffmpeg
y mezcla las capas: recortes, cambios de tono, ecualización, reverberación y fundidos.
Necesita numpy y ffmpeg.
"""
import os
import subprocess
import sys
import wave

import numpy as np

SR = 44100
OUT = os.path.dirname(os.path.abspath(__file__))
CACHE = sys.argv[1] if len(sys.argv) > 1 else os.path.join(os.path.expanduser("~"), ".cache", "bigsoundbank")
rng = np.random.default_rng(1304)

# id -> qué es (para los créditos)
FUENTES = {
	"3114": "Thunder #3", "3115": "Thunder #4", "2718": "Thunder #1", "0952": "Short welds",
	"0134": "Electric shock", "1278": "Sparkling candle #1", "1341": "Gasoline fire #2",
	"1340": "Gasoline fire #1", "1808": "Explosion #2", "0491": "Big broth in a pot",
	"3177": "Stomach gurgling #4", "0148": "Glass burst", "1529": "Splash, small #1",
	"2460": "Punch #5", "2459": "Punch #4", "2454": "Body fall #3", "2452": "Body fall #1",
	"1837": "Jumping on dirt road #1", "1022": "Fall of stone", "1800": "Whoosh #7",
	"1801": "Whoosh #8", "0127": "Sword that cuts", "1771": "Falling sheet steel bar #1",
	"1796": "Whoosh #4", "0359": "Heavy chain", "1758": "Star Wars blaster #2", "1795": "Whoosh #3",
	"0486": "Grunts", "2107": "Zombie #2", "1881": "Cat roar #1", "2111": "Zombie #6",
	"2112": "Zombie #7", "2212": "Pages that turn #5", "0363": "Great page that turns",
	"1410": "Closed book #1", "0147": "Whistling of the wind #1", "0595": "Wind",
	"1714": "Wind from inside #1", "1289": "Rain on concrete",
}


def fuente(sid):
	os.makedirs(CACHE, exist_ok=True)
	wav = os.path.join(CACHE, sid + ".wav")
	if not os.path.exists(wav):
		raw = os.path.join(CACHE, sid + ".orig")
		for url in (f"https://bigsoundbank.com/UPLOAD/flac/{sid}.flac", f"https://bigsoundbank.com/UPLOAD/bwf-en/{sid}.wav"):
			subprocess.run(["curl", "-sfL", "-m", "120", "-r", "0-25000000", "-o", raw, url], check=False)
			with open(raw, "rb") as f:
				head = f.read(4)
			if head in (b"fLaC", b"RIFF"):
				break
		else:
			raise RuntimeError(f"No se pudo descargar {sid}")
		subprocess.run(["ffmpeg", "-v", "error", "-y", "-i", raw, "-ac", "1", "-ar", str(SR), "-sample_fmt", "s16", wav], check=True)
		os.remove(raw)
	with wave.open(wav) as w:
		x = np.frombuffer(w.readframes(w.getnframes()), "<i2").astype(float) / 32768.0
	return x / (np.max(np.abs(x)) + 1e-9)


def cut(x, start, dur=None):
	a = int(start * SR)
	b = len(x) if dur is None else a + int(dur * SR)
	return x[a:b].copy()


def loudest(x, dur, step=0.05):
	"""Recorte de `dur` segundos con más energía."""
	n, s = int(dur * SR), int(step * SR)
	best, at = -1.0, 0
	for i in range(0, max(len(x) - n, 1), s):
		e = float(np.mean(x[i:i + n] ** 2))
		if e > best:
			best, at = e, i
	return x[at:at + n].copy()


def pitch(x, factor):
	"""Cambia el tono (y la duración) remuestreando, como una cinta más lenta o más rápida."""
	idx = np.arange(0, len(x) - 1, factor)
	return np.interp(idx, np.arange(len(x)), x)


def lowpass(x, cutoff):
	a = 1.0 - np.exp(-2.0 * np.pi * cutoff / SR)
	y = np.empty_like(x)
	acc = 0.0
	for i in range(len(x)):
		acc += a * (x[i] - acc)
		y[i] = acc
	return y


def highpass(x, cutoff):
	return x - lowpass(x, cutoff)


def fades(x, fin=0.005, fout=0.08):
	x = x.copy()
	a, b = min(len(x), int(fin * SR)), min(len(x), int(fout * SR))
	if a:
		x[:a] *= np.linspace(0, 1, a)
	if b:
		x[-b:] *= np.linspace(1, 0, b) ** 2
	return x


def reverb(x, seconds=1.4, wet=0.25, tone=4000):
	"""Sala de piedra: respuesta al impulso de ruido con caída exponencial."""
	n = int(seconds * SR)
	ir = rng.standard_normal(n) * np.exp(-np.linspace(0, 7, n))
	ir = lowpass(ir, tone)
	ir[: int(0.012 * SR)] = 0.0
	ir /= np.sqrt(np.sum(ir ** 2)) + 1e-9
	size = 1 << int(np.ceil(np.log2(len(x) + n)))
	y = np.fft.irfft(np.fft.rfft(x, size) * np.fft.rfft(ir, size), size)[: len(x) + n]
	dry = np.concatenate([x, np.zeros(n)])
	return dry + y * wet * (np.max(np.abs(x)) / (np.max(np.abs(y)) + 1e-9))


def mix(*capas):
	"""capas: (señal, ganancia, retraso_s)."""
	n = max(int(d * SR) + len(s) for s, g, d in capas)
	out = np.zeros(n)
	for s, g, d in capas:
		i = int(d * SR)
		out[i:i + len(s)] += s * g
	return out


def comp(x, drive=2.0):
	"""Saturación suave: más cuerpo y pegada sin recortar."""
	return np.tanh(x * drive) / np.tanh(drive)


def trim_silence(x, thr=0.01):
	a = np.where(np.abs(x) > thr * np.max(np.abs(x)))[0]
	return x[a[0]:a[-1] + 1] if len(a) else x


def loop(x, cross=1.5):
	n = int(SR * cross)
	k = np.linspace(0.0, 1.0, n)
	return np.concatenate([x[-n:] * (1 - k) + x[:n] * k, x[n:-n]])


def save(name, x, peak=0.9):
	x = np.asarray(x, dtype=float)
	x -= np.mean(x)
	x = x / (np.max(np.abs(x)) + 1e-9) * peak
	with wave.open(os.path.join(OUT, name + ".wav"), "wb") as w:
		w.setnchannels(1)
		w.setsampwidth(2)
		w.setframerate(SR)
		w.writeframes((x * 32767).astype("<i2").tobytes())
	print(f"{name}.wav  {len(x) / SR:.2f}s")


def main():
	s = {k: fuente(k) for k in FUENTES}

	# Rayo: chasquido de arco eléctrico sobre un trueno cercano.
	trueno_cerca = trim_silence(cut(s["3115"], 1.0, 4.5), 0.05)
	arco = loudest(s["0952"], 0.45)
	descarga = loudest(s["0134"], 0.35)
	save("rayo", fades(reverb(mix((highpass(arco, 300), 0.9, 0.0), (descarga, 0.6, 0.02),
		(pitch(trueno_cerca, 1.15), 1.1, 0.03)), 1.2, 0.2), fout=0.6))

	# Chispa: descarga corta.
	save("chispa", fades(mix((highpass(loudest(s["0952"], 0.3), 400), 1.0, 0.0), (loudest(s["0134"], 0.25), 0.5, 0.0))))

	# Fuego: gasolina que prende de golpe (el "fuum") y sigue ardiendo.
	prende = cut(s["1341"], 0.15, 1.9)
	prende2 = cut(s["1340"], 0.1, 1.5)
	save("fuego", fades(mix((prende, 1.0, 0.0), (pitch(prende2, 0.8), 0.5, 0.03)), 0.003, 0.5))

	# Explosión: estallido real, la llamarada grave y la cola de un trueno.
	bang = s["1808"]
	cola = pitch(cut(s["3114"], 1.0, 4.0), 0.75)
	save("explosion", fades(cut(comp(reverb(mix((bang, 1.0, 0.0), (pitch(prende, 0.6), 0.8, 0.0),
		(lowpass(cola, 900), 0.9, 0.02)), 1.6, 0.2), 1.6), 0.0, 3.5), fout=1.2))

	# Veneno: olla hirviendo espesa y un gorgoteo grave.
	hierve = loudest(s["0491"], 1.2)
	gorgoteo = pitch(cut(s["3177"], 0.15, 1.4), 0.75)
	save("veneno", fades(mix((hierve, 0.8, 0.0), (gorgoteo, 1.0, 0.05)), 0.03, 0.35))

	# Chapoteo ácido: frasco que revienta, salpicadura y burbujeo.
	vidrio = cut(s["0148"], 0.05, 1.1)
	salpica = cut(s["1529"], 0.05, 0.8)
	save("chapoteo", fades(mix((vidrio, 0.9, 0.0), (salpica, 0.8, 0.02), (cut(hierve, 0, 0.8), 0.4, 0.15)), 0.002, 0.3))

	# Golpe: puñetazo con el cuerpo de una caída, más grave para que pese.
	punch = trim_silence(cut(s["2460"], 0.0, 0.45), 0.02)
	caida = trim_silence(cut(s["2454"], 0.05, 0.6), 0.02)
	save("golpe", fades(comp(mix((pitch(punch, 0.8), 1.0, 0.0), (lowpass(pitch(caida, 0.7), 2500), 0.7, 0.0)), 1.8), fout=0.12))

	# Pisotón: tierra, piedras sueltas y un golpe sordo, en una sala grande.
	salto = trim_silence(cut(s["1837"], 0.45, 0.6), 0.02)
	piedras = cut(s["1022"], 0.15, 1.4)
	save("pisoton", fades(cut(comp(reverb(mix((pitch(salto, 0.55), 1.0, 0.0), (pitch(caida, 0.5), 0.9, 0.0),
		(piedras, 0.45, 0.06), (lowpass(cut(cola, 0.0, 1.5), 500), 0.5, 0.0)), 1.2, 0.22), 1.5), 0.0, 2.0), fout=0.8))

	# Zarpazo: espada que corta el aire.
	save("zarpazo", fades(trim_silence(pitch(cut(s["1801"], 0.15, 0.6), 0.9), 0.02), 0.002, 0.08))

	# Corte: tajo de espada con el timbre de una barra de acero.
	save("corte", fades(mix((trim_silence(cut(s["0127"], 0.0, 0.6), 0.02), 1.0, 0.0),
		(trim_silence(cut(s["1771"], 0.05, 0.6), 0.02), 0.35, 0.03)), 0.002, 0.15))

	# Látigo / cadena: silbido de cuerda y cadena pesada.
	save("latigo", fades(mix((trim_silence(cut(s["1796"], 0.2, 0.4), 0.02), 1.0, 0.0),
		(loudest(s["0359"], 0.7), 0.55, 0.12)), 0.002, 0.2))

	# Disparo: proyectil de energía (resorte metálico, como el blaster del cine) con silbido de aire.
	save("disparo", fades(mix((trim_silence(s["1758"], 0.02), 1.0, 0.0), (pitch(trim_silence(cut(s["1795"], 0.2, 0.35), 0.02), 1.3), 0.4, 0.0))))

	# Carga de hechizo: chisporroteo al revés que crece hasta el lanzamiento.
	chispas = loudest(s["1278"], 1.0)
	aire = trim_silence(cut(s["1800"], 0.2, 0.4), 0.02)
	carga = mix((chispas[::-1] * np.linspace(0.1, 1.0, len(chispas)) ** 2, 0.7, 0.0), (aire[::-1], 0.8, 1.0 - len(aire) / SR))
	save("carga", fades(reverb(carga, 0.8, 0.25), 0.05, 0.25))

	# Rugido de jefe: gruñido humano, zombi y maullido de gato muy grave, en una sala de piedra.
	g1 = pitch(loudest(s["0486"], 1.3), 0.72)
	g2 = pitch(loudest(s["2107"], 1.2), 0.62)
	g3 = pitch(trim_silence(s["1881"], 0.03), 0.42)
	save("rugido", fades(comp(reverb(mix((g1, 1.0, 0.0), (g2, 0.7, 0.05), (lowpass(g3, 3500), 0.6, 0.1)), 2.2, 0.3, 3000), 1.4), 0.03, 0.9))

	# Gruñido corto de enemigo.
	save("grunido", fades(reverb(pitch(trim_silence(cut(s["2111"], 0.0, 0.9), 0.02), 0.82), 0.7, 0.15), 0.01, 0.3))

	# Muerte: estertor que se apaga y el cuerpo que cae.
	estertor = pitch(trim_silence(cut(s["2112"], 0.0, 1.3), 0.02), 0.66)
	estertor *= np.linspace(1.0, 0.2, len(estertor))
	save("muerte", fades(reverb(mix((estertor, 0.9, 0.0), (trim_silence(cut(s["2452"], 0.0, 1.0), 0.02), 1.0, 0.55)), 1.0, 0.18), 0.01, 0.4))

	# Papeles y libros: páginas que vuelan y un libro que se cierra.
	save("papeles", fades(mix((cut(s["0363"], 0.1, 1.0), 0.8, 0.0), (cut(s["2212"], 0.6, 0.8), 0.6, 0.15),
		(trim_silence(cut(s["1410"], 0.35, 0.4), 0.02), 0.7, 0.45)), 0.01, 0.15))

	# Truenos lejanos para la tormenta del ambiente.
	save("trueno_lejano_1", fades(lowpass(trim_silence(cut(s["3114"], 0.3, 10.0), 0.03), 2500), 0.05, 2.0))
	save("trueno_lejano_2", fades(lowpass(trim_silence(cut(s["2718"], 0.2, 12.0), 0.03), 2500), 0.05, 2.5))

	# Ambiente: viento que silba en ruinas sobre un viento grave.
	silbido = cut(s["0147"], 20.0, 24.0)
	grave = lowpass(cut(s["0595"], 10.0, 24.0), 900)
	save("viento", loop(mix((silbido, 0.7, 0.0), (grave, 1.0, 0.0)), 2.0), 0.7)

	# Ambiente: lluvia real sobre piedra.
	save("lluvia", loop(cut(s["1289"], 20.0, 16.0), 2.0), 0.7)

	# Ambiente: rumor grave de un lugar abandonado (viento interior a media velocidad).
	rumor = lowpass(pitch(cut(s["1714"], 2.0, 20.0), 0.5), 700)
	save("zumbido", loop(rumor[: int(SR * 30)], 2.5), 0.6)


if __name__ == "__main__":
	main()
