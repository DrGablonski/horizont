# Horizont – App-Icon

Die Apple-Apps verwenden den Render `3d/Horizont.png` (2048 × 2048 Pixel) aus
`3d/Horizont.blend`. Die fertigen PNGs liegen in den Asset-Katalogen der drei
Apps. Für den App-Build ist Blender nicht erforderlich.

- **macOS** verwendet die räumliche Ansicht auf transparentem Grund. Das Motiv
  wird auf der sichtbaren Fläche zentriert und füllt 7/8 der Bildhöhe aus.
  `AppIcon.appiconset` enthält die Größen 16, 32, 64, 128, 256, 512 und 1024 Pixel.
- **iPhone und iPad** verwenden dieselbe randlose Vorderansicht in 1024 × 1024
  Pixeln ohne Alphakanal. Das System rundet die Ecken. Die Eckpunkte für die
  perspektivische Entzerrung im Render sind ab oben links im Uhrzeigersinn
  `(386, 254)`, `(1705, 384)`, `(1590, 1780)` und `(274, 1649)`.
- **Login und Seitenleiste** verwenden auf allen drei Plattformen die
  Mac-Varianten mit 256 und 512 Pixeln in `BrandIcon.imageset`.

Der frühere PhotoCraft-Entwurf in `horizon-icon.pcraft` und
`horizon-icon-master-1024.png` liegt den Web-App-Icons in `static/` zugrunde.
