import maplibregl from 'maplibre-gl'
import type { FeatureCollection, LineString } from 'geojson'
import 'maplibre-gl/dist/maplibre-gl.css'
import './maps.css'

type Coordinate = [number, number] // GeoJSON / MapLibre always use longitude, latitude.
type TrackPoint = { lat: number; lon: number; dist?: number | null; t?: number | null }
const LIGHT_STYLE = 'https://tiles.openfreemap.org/styles/liberty'
const DARK_STYLE = 'https://tiles.openfreemap.org/styles/dark'
const SOURCE = 'running-route'
const emptyData = (): FeatureCollection<LineString> => ({ type: 'FeatureCollection', features: [] })

function validCoordinate(c: number[]): c is Coordinate {
  return c.length >= 2 && Number.isFinite(c[0]) && Number.isFinite(c[1]) && Math.abs(c[0]!) <= 180 && Math.abs(c[1]!) <= 90
}

export class RunningMap {
  readonly map: maplibregl.Map
  private data = emptyData()
  private routeMode = false
  private styleReady = false
  private endpoints: maplibregl.Marker[] = []
  private resizeObserver: ResizeObserver
  private themeObserver: MutationObserver
  private notice: HTMLDivElement
  private styleUrl: string
  private fallbackTimer: ReturnType<typeof setTimeout>
  private removed = false

  constructor(container: HTMLElement | string, center: Coordinate = [37.618423, 55.751244], zoom = 13) {
    const element = typeof container === 'string' ? document.getElementById(container) : container
    if (!element) throw new Error('Map container not found')
    this.notice = document.createElement('div')
    this.notice.className = 'running-map-notice'
    this.notice.setAttribute('role', 'status')
    this.notice.hidden = true
    // Keep an ordinary visible message if this device cannot create a WebGL context.
    try {
      this.styleUrl = this.themeStyle()
      this.map = new maplibregl.Map({ container: element, center, zoom, style: this.styleUrl,
        attributionControl: { compact: true }, maxZoom: 20 })
    } catch (error) {
      this.notice.hidden = false
      this.notice.textContent = 'Карта недоступна: включите WebGL в браузере.'
      element.append(this.notice)
      throw error
    }
    element.append(this.notice)
    this.map.addControl(new maplibregl.NavigationControl({ showCompass: false }), 'top-right')
    this.map.on('style.load', () => {
      this.styleReady = true
      clearTimeout(this.fallbackTimer)
      this.draw()
    })
    this.map.on('error', () => {
      this.notice.textContent = 'Не удалось загрузить часть карты. Проверьте соединение.'
      this.notice.hidden = false
    })
    this.map.on('idle', () => {
      // Only clear a basemap error after the real style and its sources loaded.
      if (this.map.getStyle().sources.openmaptiles && this.map.areTilesLoaded()) this.notice.hidden = true
    })
    this.fallbackTimer = this.armFallback()
    this.resizeObserver = new ResizeObserver(() => this.map.resize())
    this.resizeObserver.observe(element)
    this.themeObserver = new MutationObserver(() => {
      const style = this.themeStyle()
      if (style !== this.styleUrl) {
        this.styleUrl = style
        this.styleReady = false
        clearTimeout(this.fallbackTimer)
        this.fallbackTimer = this.armFallback()
        this.map.setStyle(style)
      }
    })
    this.themeObserver.observe(document.documentElement, { attributes: true, attributeFilter: ['data-theme'] })
  }

  private themeStyle(): string {
    return document.documentElement.getAttribute('data-theme') === 'dark' ? DARK_STYLE : LIGHT_STYLE
  }

  private armFallback() {
    return setTimeout(() => {
      if (this.removed || this.styleReady) return
      // A basemap outage must not prevent the user's track from being displayed.
      this.map.setStyle({ version: 8, sources: {}, layers: [
        { id: 'background', type: 'background', paint: { 'background-color': '#e5e7eb' } },
      ] })
      this.notice.textContent = 'Подложка карты недоступна. Показываем маршрут без неё.'
      this.notice.hidden = false
    }, 12000)
  }

  private draw() {
    if (this.removed || !this.styleReady) return
    const source = this.map.getSource(SOURCE) as maplibregl.GeoJSONSource | undefined
    if (source) source.setData(this.data)
    else {
      this.map.addSource(SOURCE, { type: 'geojson', data: this.data })
      this.map.addLayer({ id: SOURCE + '-glow', type: 'line', source: SOURCE,
        layout: { 'line-cap': 'round', 'line-join': 'round' },
        paint: { 'line-color': '#F85C1E', 'line-width': 11, 'line-opacity': this.routeMode ? 0.22 : 0 } })
      this.map.addLayer({ id: SOURCE, type: 'line', source: SOURCE,
        layout: { 'line-cap': 'round', 'line-join': 'round' },
        paint: { 'line-color': ['get', 'color'], 'line-width': this.routeMode ? 5 : 4, 'line-opacity': 0.95 } })
    }
    this.map.setPaintProperty(SOURCE + '-glow', 'line-opacity', this.routeMode ? 0.22 : 0)
    this.map.setPaintProperty(SOURCE, 'line-width', this.routeMode ? 5 : 4)
  }

  fitCoordinates(coordinates: number[][], padding = 24) {
    const valid = coordinates.filter(validCoordinate)
    if (!valid.length) return
    const bounds = valid.reduce((b, c) => b.extend(c), new maplibregl.LngLatBounds(valid[0]!, valid[0]!))
    this.map.fitBounds(bounds, { padding, maxZoom: 17, duration: 0 })
  }

  setRoute(coordinates: number[][]) {
    this.routeMode = true
    // Preserve gaps rather than drawing a shortcut across invalid GPS samples.
    this.data = emptyData()
    let line: Coordinate[] = []
    const flush = () => {
      if (line.length >= 2) this.data.features.push({ type: 'Feature', properties: { color: '#F85C1E' },
        geometry: { type: 'LineString', coordinates: line } })
      line = []
    }
    for (const c of coordinates) {
      if (validCoordinate(c)) line.push([c[0], c[1]])
      else flush()
    }
    flush()
    this.draw()
    this.fitCoordinates(coordinates, 60)
  }

  setTrack(points: TrackPoint[], startLabel = 'Старт', finishLabel = 'Финиш') {
    this.routeMode = false
    this.endpoints.forEach(m => m.remove())
    this.endpoints = []
    this.data = emptyData()
    const paces = points.map((p, i) => {
      const prev = points[i - 1]
      const distance = prev && p.dist != null && prev.dist != null ? p.dist - prev.dist : 0
      const seconds = prev && p.t != null && prev.t != null ? p.t - prev.t : 0
      const pace = distance > 0 && seconds > 0 ? seconds / 60 / distance : null
      return pace !== null && Number.isFinite(pace) ? pace : null
    })
    const sorted = paces.filter((p): p is number => p !== null).sort((a, b) => a - b)
    const thresholds = [0.2, 0.4, 0.6, 0.8].map(q => sorted[Math.min(sorted.length - 1, Math.floor(q * sorted.length))] ?? 0)
    const ramp = ['#C2440E', '#F85C1E', '#F8834B', '#FBB489', '#FDE4D3']
    for (let i = 1; i < points.length; i++) {
      const a = points[i - 1]!, b = points[i]!
      const first = [a.lon, a.lat], second = [b.lon, b.lat]
      if (!validCoordinate(first) || !validCoordinate(second)) continue
      const pace = paces[i]
      const bucket = pace == null ? 2 : thresholds.findIndex(t => pace <= t)
      this.data.features.push({ type: 'Feature', properties: { color: ramp[bucket === -1 ? 4 : bucket] },
        geometry: { type: 'LineString', coordinates: [first, second] } })
    }
    const valid = points.map(p => [p.lon, p.lat]).filter(validCoordinate)
    if (valid.length) {
      this.endpoints.push(this.marker(valid[0]!, '#16A34A', startLabel),
        this.marker(valid[valid.length - 1]!, '#DC2626', finishLabel))
    }
    this.draw()
    this.fitCoordinates(valid)
  }

  marker(coordinate: Coordinate, color: string, label: string, onDrag?: (lat: number, lng: number) => void) {
    const element = document.createElement('div')
    element.className = 'running-map-marker'
    element.style.backgroundColor = color
    element.title = label
    element.setAttribute('aria-label', label)
    const marker = new maplibregl.Marker({ element, draggable: !!onDrag }).setLngLat(coordinate).addTo(this.map)
    if (onDrag) marker.on('dragend', () => {
      const point = marker.getLngLat()
      onDrag(point.lat, point.lng)
    })
    return marker
  }

  remove() {
    this.removed = true
    clearTimeout(this.fallbackTimer)
    this.resizeObserver.disconnect()
    this.themeObserver.disconnect()
    this.endpoints.forEach(m => m.remove())
    this.map.remove()
    this.notice.remove()
  }
}

export function createMap(container: HTMLElement | string) { return new RunningMap(container) }
export function createTrackMap(container: HTMLElement | string, points: TrackPoint[], startLabel?: string, finishLabel?: string) {
  const map = new RunningMap(container)
  map.setTrack(points, startLabel, finishLabel)
  return map
}
