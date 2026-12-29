<div align="center">
  <img src="assets/icon.png" alt="Monitor BCV logo" width="96" height="96" />
  <h1>Monitor BCV</h1>
  <p><strong>Tasas oficiales del BCV (USD, EUR) y referencia USDT (Binance P2P) en Venezuela</strong></p>

  <p>
    <img src="https://img.shields.io/badge/Flutter-3.x-02569B?style=flat-square&logo=flutter&logoColor=white" alt="Flutter" />
    <img src="https://img.shields.io/badge/Dart-3.x-0175C2?style=flat-square&logo=dart&logoColor=white" alt="Dart" />
    <img src="https://img.shields.io/badge/Android-APK-3DDC84?style=flat-square&logo=android&logoColor=white" alt="Android" />
    <img src="https://img.shields.io/badge/iOS-Ready-000000?style=flat-square&logo=apple&logoColor=white" alt="iOS Ready" />
  </p>
</div>

---

Aplicación móvil rápida, ligera y multiplataforma construida en **Flutter** a partir del proyecto web [bcv-project](https://github.com/Tepille3/bcv-project). Consulta las tasas vigentes en Venezuela, navega por el historial de fechas y convierte montos en tiempo real incluso sin conexión.

## Características

- **Tasas en vivo:**
  - **USD** (Dólar oficial BCV) — azul (`#3B82F6`)
  - **EUR** (Euro oficial BCV) — celeste (`#38BDF8`)
  - **USDT** (Referencia Binance P2P: promedio de la mediana de compra y venta) — ámbar (`#F59E0B`)
- **Arquitectura híbrida (`API + Fallback`):**
  1. Consulta primero el backend en Vercel (`https://bcv-project.vercel.app`) respaldado por **Upstash Redis**.
  2. Si la API no responde, realiza **fallback directo** desde la app hacia `www.bcv.org.ve` (y sus endpoints `/backend/abrir-bcv-dolar` / `/backend/abrir-bcv-euro`) y **Binance P2P**.
  3. Guarda los resultados en **caché local** (`shared_preferences`) para abrir al instante sin conexión.
- **Conversor bidireccional en tiempo real:** `USD` / `EUR` / `USDT` ↔ `VES` con formato venezolano (`1.234,56`) estilo cajero y botón de copiar.
- **Historial y calendario:** accesos rápidos a las fechas recientes (oculta la tasa futura *Próxima* cuando `USDT` está seleccionado) y búsqueda por fecha con selector nativo hasta **3 años atrás**.
- **Interfaz moderna:** tema oscuro por defecto y tema claro persistente, *pull-to-refresh* y *tap para copiar* la tasa principal.

## Cómo funciona la obtención de datos

```text
App Flutter (Monitor BCV)
  ├─ 1. API Vercel + Upstash Redis (/api/consulta y /api/rates-by-date)
  ├─ 2. Fallback directo (si falla la API): bcv.org.ve + Binance P2P
  └─ 3. Caché offline local (shared_preferences)
```

> Las credenciales de Upstash Redis **no** se incluyen en la app móvil; se mantienen únicamente en el backend de Vercel.

## Descarga e instalación (Android)

1. Ve a la sección de [**Releases**](../../releases) del repositorio.
2. Descarga `bcv-monitor-app-1.0.0.apk`.
3. Ábrelo en tu dispositivo Android y permite la instalación desde fuentes desconocidas si el sistema lo solicita.

## Estructura del proyecto

```text
lib/
├── main.dart                 # Interfaz Material 3, conversor, historial y temas
├── models/
│   └── rate_models.dart      # Modelos de moneda, tasas y snapshot
├── services/
│   └── rate_service.dart     # API, fallback directo (BCV + Binance P2P) y caché
└── utils/
    └── number_utils.dart     # Parseo/formato numérico VE y zona horaria VET (UTC-4)
.github/workflows/
└── ios-build.yml             # Workflow manual para generar el .ipa sin firma en macOS
```

## Desarrollo local

```powershell
# Instalar dependencias
flutter pub get

# Analizar código y ejecutar pruebas unitarias
flutter analyze
flutter test

# Ejecutar en dispositivo conectado
flutter run

# Compilar APK de producción
flutter build apk --release

# APK más liviano por arquitectura (opcional)
flutter build apk --release --split-per-abi
```

## Compilar para iOS (sin Mac)

El repositorio incluye el workflow manual [`.github/workflows/ios-build.yml`](.github/workflows/ios-build.yml). Cuando quieras generar el build para iPhone:

1. Ve a **Actions → Build iOS (Unsigned IPA) → Run workflow**.
2. Descarga el artifact `bcv-monitor-ios-unsigned` con el archivo `bcv_monitor_unsigned.ipa`.
3. Instálalo en tu iPhone usando **Sideloadly** o **AltStore**.

## Proyecto relacionado

- Backend y versión web: [Tepille3/bcv-project](https://github.com/Tepille3/bcv-project)
