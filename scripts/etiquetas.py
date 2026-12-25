#!/usr/bin/env python3
"""Hace las etiquetas y el botón de descarga del README, con las letras convertidas en trazos.

    python3 scripts/etiquetas.py 0.2.0      (necesita fontTools)
"""
import math
import re
import sys
from pathlib import Path

from fontTools.pens.svgPathPen import SVGPathPen
from fontTools.pens.transformPen import TransformPen
from fontTools.ttLib import TTFont
from fontTools.varLib.instancer import instantiateVariableFont

if len(sys.argv) != 2:
    sys.exit(__doc__)
RAIZ = Path(__file__).resolve().parent.parent
DESTINO = RAIZ / "docs/imagenes/ficha"
VERDE, CREMA, AMARILLO, NEGRO = "#00604e", "#fff5e4", "#ffcb57", "#1b1211"
ARCHIVO = RAIZ / "App/Resources/Letra/GoogleSansFlex-Rounded.ttf"
KERN = TTFont(ARCHIVO)["GPOS"].table


def letra(peso):
    fuente = TTFont(ARCHIVO)
    # Ni las medidas globales ni el kern variable hacen falta, y algunas versiones de fontTools fallan con ellos.
    del fuente["MVAR"], fuente["GPOS"]
    return instantiateVariableFont(fuente, {"wght": peso, "wdth": 100})


def interletra(a, b):
    """El ajuste entre dos signos (kern de GPOS), en unidades de la letra."""
    tabla, total = KERN, 0
    indices = {i for f in tabla.FeatureList.FeatureRecord if f.FeatureTag == "kern" for i in f.Feature.LookupListIndex}
    for i in sorted(indices):
        for sub in tabla.LookupList.Lookup[i].SubTable:
            sub = getattr(sub, "ExtSubTable", sub)
            if a not in sub.Coverage.glyphs:
                continue
            if sub.Format == 1:
                pares = sub.PairSet[sub.Coverage.glyphs.index(a)].PairValueRecord
                valor = next((p.Value1 for p in pares if p.SecondGlyph == b), None)
                if valor is None:
                    continue
            else:
                clase = sub.Class1Record[sub.ClassDef1.classDefs.get(a, 0)]
                valor = clase.Class2Record[sub.ClassDef2.classDefs.get(b, 0)].Value1
            total += getattr(valor, "XAdvance", 0)
            break
    return total


def trazos(fuente, texto, cuerpo):
    """Devuelve el ancho del texto y una función que da su trazo a partir de (x, línea de base)."""
    escala = cuerpo / fuente["head"].unitsPerEm
    signos = [fuente.getBestCmap()[ord(c)] for c in texto]
    dibujos, sitios, x = fuente.getGlyphSet(), [], 0
    for i, signo in enumerate(signos):
        x += interletra(signos[i - 1], signo) if i else 0
        sitios.append((signo, x))
        x += dibujos[signo].width

    def camino(izquierda, base):
        lapiz = SVGPathPen(dibujos)
        for signo, dx in sitios:
            dibujos[signo].draw(TransformPen(lapiz, (escala, 0, 0, -escala, izquierda + dx * escala, base)))
        # Dos decimales sobran.
        return re.sub(r"-?\d+\.\d+(e-?\d+)?", lambda m: f"{float(m[0]):.2f}".rstrip("0").rstrip("."), lapiz.getCommands())

    return x * escala, camino


def guarda(nombre, ancho, alto, titulo, dentro):
    (DESTINO / nombre).write_text(
        f'<svg xmlns="http://www.w3.org/2000/svg" width="{ancho}" height="{alto}" viewBox="0 0 {ancho} {alto}" role="img">'
        f"<title>{titulo}</title>{dentro}</svg>\n", encoding="utf-8")


def etiqueta(nombre, clave, valor, fondo):
    ancho_c, camino_c = trazos(FINA, clave, 15)
    ancho_v, camino_v = trazos(GRUESA, valor, 15)
    corte, total = math.ceil(ancho_c) + 20, math.ceil(ancho_c) + math.ceil(ancho_v) + 40
    # Cada mitad es un trazo propio: así la junta cae en un píxel entero y no deja cerco.
    # El crema casi no se ve sobre una página blanca: lleva un filo.
    filo = (f'<path fill="none" stroke="#ecdcc3" d="M{corte} .5H{total - 6}Q{total - .5} .5 {total - .5} 6V22Q{total - .5} 27.5 {total - 6} 27.5H{corte}"/>'
            if fondo == CREMA else "")
    guarda(nombre, total, 28, f"{clave}: {valor}",
           f'<path fill="{VERDE}" d="M6 0H{corte}V28H6Q0 28 0 22V6Q0 0 6 0Z"/>'
           f'<path fill="{fondo}" d="M{corte} 0H{total - 6}Q{total} 0 {total} 6V22Q{total} 28 {total - 6} 28H{corte}Z"/>'
           + filo +
           f'<path fill="{CREMA}" d="{camino_c((corte - ancho_c) / 2, 19)}"/>'
           f'<path fill="{NEGRO}" d="{camino_v(corte + (total - corte - ancho_v) / 2, 19)}"/>')


def boton():
    texto = "Descargar para Mac"
    ancho_t, camino = trazos(GRUESA, texto, 21)
    w, hueco = 44, 13  # ancho de la cabeza y separación con el texto
    izquierda, arriba = (300 - w - hueco - ancho_t) / 2, (64 - 0.94 * w) / 2
    # La cabeza y los ojos, con las proporciones del icono (scripts/icono.swift).
    cx, arr, aba, k = izquierda + w / 2, 0.498 * w, 0.442 * w, 0.5523
    medio, bajo, der = arriba + arr, arriba + arr + aba, izquierda + w
    cabeza = (f"M{cx:.2f} {arriba:.2f}"
              f"C{cx + k * w / 2:.2f} {arriba:.2f} {der:.2f} {medio - k * arr:.2f} {der:.2f} {medio:.2f}"
              f"C{der:.2f} {medio + k * aba:.2f} {cx + k * w / 2:.2f} {bajo:.2f} {cx:.2f} {bajo:.2f}"
              f"C{cx - k * w / 2:.2f} {bajo:.2f} {izquierda:.2f} {medio + k * aba:.2f} {izquierda:.2f} {medio:.2f}"
              f"C{izquierda:.2f} {medio - k * arr:.2f} {cx - k * w / 2:.2f} {arriba:.2f} {cx:.2f} {arriba:.2f}Z")
    ojo = 0.231 * w
    ojos = "".join(
        f'<ellipse cx="{cx + 0.02 * w + lado * ojo * 0.72:.2f}" cy="{arriba + 0.45 * w:.2f}" rx="{ojo * 0.47:.2f}" ry="{ojo / 2:.2f}" fill="{CREMA}"/>'
        for lado in (-1, 1))
    guarda("descargar.svg", 300, 64, texto,
           '<linearGradient id="n" gradientUnits="userSpaceOnUse" x1="126" y1="-30" x2="174" y2="94">'
           '<stop stop-color="#ffa368"/><stop offset=".58" stop-color="#ff8c4b"/><stop offset="1" stop-color="#fb7f3c"/></linearGradient>'
           '<rect width="300" height="64" rx="32" fill="url(#n)"/>'
           # La inclinación del icono: cabeza y ojos a la vez.
           f'<g transform="rotate(-6 {cx:.2f} 32)"><path fill="{NEGRO}" d="{cabeza}"/>{ojos}</g>'
           f'<path fill="{NEGRO}" d="{camino(der + hueco, 39.5)}"/>')


FINA, GRUESA = letra(560), letra(730)
DESTINO.mkdir(parents=True, exist_ok=True)
etiqueta("licencia.svg", "licencia", "no comercial", AMARILLO)
etiqueta("version.svg", "versión", sys.argv[1], AMARILLO)
etiqueta("plataforma.svg", "para", "Mac y iPad", CREMA)
etiqueta("precio.svg", "precio", "gratis", AMARILLO)
etiqueta("idioma.svg", "idioma", "español", AMARILLO)
boton()
