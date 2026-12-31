# Créer un fond d'écran

Un fond d'écran est un dossier dont le nom finit par `.estran`. Il s'importe par glisser-déposer ou par double-clic, sans compilation ni signature.

```
mon-fond.estran/
├── manifest.json
└── shader.metal   ou   index.html
```

```json
{
  "name": "Mon fond",
  "kind": "generative",
  "entry": "shader.metal",
  "author": "Votre nom",
  "category": "abstract",
  "interactive": true
}
```

| Champ | Valeurs |
|---|---|
| `kind` | `generative`, `web`, `video`, `animated`, `still` |
| `entry` | fichier à ouvrir, obligatoirement dans le dossier |
| `category` | `minimal`, `abstract`, `nature`, `technology`, `other` |
| `interactive` | `true` pour recevoir la position du pointeur |

## Shader Metal

Le fichier définit une fonction `wallpaper`. Estran fournit le reste.

```metal
fragment float4 wallpaper(float4 position [[position]], constant Frame &f [[buffer(0)]]) {
    float2 uv = position.xy / f.resolution;
    float3 color = mix(float3(0.05, 0.2, 0.25), float3(0.9, 0.7, 0.5), uv.y + 0.1 * sin(f.time + uv.x * 6));
    return finish(color, position);
}
```

- `f.resolution` : taille en pixels
- `f.time` : secondes
- `f.pointer` : de 0 à 1 depuis le coin supérieur gauche, négatif s'il est absent

Fonctions disponibles : `hash21`, `hash22`, `valueNoise`, `fbm(p, octaves)`, et `finish`, qui évite les bandes dans les dégradés.

Pour connaître le temps GPU d'une image :

```bash
swift run -c release EstranBench shaders Resources/Wallpapers
```

Visez moins de 5 ms en 1920 × 1080 sur une puce M1 Pro.

## Page web

HTML, CSS, JavaScript, Canvas, WebGL et modules fonctionnent. Utilisez `requestAnimationFrame` : Estran le ralentit selon le profil et l'arrête quand le bureau est masqué. Les événements `pointermove` et `click` arrivent si `interactive` vaut `true`.

Le réseau est coupé, sauf si l'utilisateur l'autorise : embarquez vos bibliothèques dans le dossier.
