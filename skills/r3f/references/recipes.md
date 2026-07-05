---
name: r3f
description: "React Three Fiber skill for declarative 3D in React. USE when building React apps with Three.js, using @react-three/fiber, drei, zustand with 3D, or the user mentions R3F, react-three, Canvas component, useFrame, useThree. Even if they just say 'React 3D' or 'declarative Three.js'. For vanilla Three.js, see threejs skill. For WebGPU/TSL, see webgpu-threejs-tsl skill."
metadata:
  author: jonathan
  version: "1.0.0"
---

# R3F Recipes

## Product Configurator

```tsx
import { create } from 'zustand'
import { Canvas } from '@react-three/fiber'
import { OrbitControls, Environment, useGLTF, ContactShadows, PresentationControls } from '@react-three/drei'

const useConfigurator = create((set) => ({
  color: '#ff6600',
  material: 'leather',
  setColor: (color: string) => set({ color }),
  setMaterial: (material: string) => set({ material }),
}))

function ProductModel() {
  const { scene, nodes } = useGLTF('/models/product.glb')
  const color = useConfigurator((s) => s.color)

  return (
    <PresentationControls
      global
      rotation={[0.13, 0.1, 0]}
      polar={[-0.4, 0.2]}
      azimuth={[-1, 0.75]}
      config={{ mass: 2, tension: 400 }}
      snap={{ mass: 4, tension: 400 }}
    >
      <primitive object={scene}>
        {/* Override specific material */}
        {nodes.Shell && (
          <meshStandardMaterial attach-to={nodes.Shell} color={color} roughness={0.3} />
        )}
      </primitive>
    </PresentationControls>
  )
}

function ConfiguratorApp() {
  const { color, setColor } = useConfigurator()

  return (
    <>
      <Canvas shadows camera={{ position: [0, 0, 4], fov: 40 }}>
        <ambientLight intensity={0.5} />
        <Environment preset="studio" />
        <Suspense fallback={null}>
          <ProductModel />
        </Suspense>
        <ContactShadows position={[0, -1, 0]} opacity={0.5} blur={2} />
      </Canvas>
      {/* HTML UI outside Canvas */}
      <div className="configurator-ui">
        {['#ff6600', '#0066ff', '#333333'].map((c) => (
          <button
            key={c}
            style={{ background: c, border: color === c ? '3px solid white' : 'none' }}
            onClick={() => setColor(c)}
          />
        ))}
      </div>
    </>
  )
}
```

---

## 3D Portfolio / Landing Page

```tsx
import { ScrollControls, Scroll, useScroll, Float, Text } from '@react-three/drei'

function PortfolioScene() {
  return (
    <Canvas camera={{ position: [0, 0, 5], fov: 50 }}>
      <Environment preset="sunset" />
      <ScrollControls pages={4} damping={0.3}>
        {/* 3D content scrolls in 3D space */}
        <Scroll>
          <Section1 />
          <Section2 />
          <Section3 />
        </Scroll>
        {/* HTML content scrolls in sync */}
        <Scroll html>
          <section style={{ height: '100vh', display: 'flex', alignItems: 'center' }}>
            <h1 style={{ marginLeft: '10vw', color: 'white' }}>Welcome</h1>
          </section>
          <section style={{ height: '100vh' }}>{/* ... */}</section>
        </Scroll>
      </ScrollControls>
    </Canvas>
  )
}

function Section1() {
  const scroll = useScroll()
  const ref = useRef<THREE.Group>(null!)

  useFrame(() => {
    const r = scroll.range(0, 1 / 4)
    ref.current.rotation.y = r * Math.PI * 0.5
    ref.current.position.x = r * -2
  })

  return (
    <group ref={ref}>
      <Float speed={2} floatIntensity={0.5}>
        <mesh>
          <torusKnotGeometry args={[1, 0.3, 128, 32]} />
          <meshStandardMaterial color="hotpink" metalness={0.8} roughness={0.2} />
        </mesh>
      </Float>
    </group>
  )
}
```

---

## Interactive Data Visualization

```tsx
function BarChart({ data }: { data: { label: string; value: number }[] }) {
  return (
    <group>
      {data.map((d, i) => (
        <Bar key={d.label} index={i} value={d.value} label={d.label} total={data.length} />
      ))}
    </group>
  )
}

function Bar({ index, value, label, total }: { index: number; value: number; label: string; total: number }) {
  const ref = useRef<THREE.Mesh>(null!)
  const [hovered, setHovered] = useState(false)
  const height = value / 100 * 3 // normalize

  const x = (index - total / 2) * 1.2

  useFrame((_, delta) => {
    // Animate to target height
    ref.current.scale.y = THREE.MathUtils.lerp(ref.current.scale.y, height, delta * 4)
  })

  return (
    <group position={[x, 0, 0]}>
      <mesh
        ref={ref}
        position={[0, height / 2, 0]}
        onPointerOver={() => setHovered(true)}
        onPointerOut={() => setHovered(false)}
      >
        <boxGeometry args={[0.8, 1, 0.8]} />
        <meshStandardMaterial color={hovered ? 'hotpink' : 'steelblue'} />
      </mesh>
      <Text position={[0, -0.3, 0.5]} fontSize={0.2} color="white" anchorY="top">
        {label}
      </Text>
      {hovered && (
        <Html position={[0, height + 0.5, 0]} center>
          <div className="tooltip">{value}</div>
        </Html>
      )}
    </group>
  )
}
```

---

## Static Scene with On-Demand Rendering

For configurators, editors, or any scene that only changes on interaction:

```tsx
function StaticApp() {
  return (
    <Canvas frameloop="demand">
      <StaticScene />
      <InvalidateOnChange />
    </Canvas>
  )
}

function InvalidateOnChange() {
  const invalidate = useThree((s) => s.invalidate)

  // Invalidate on any orbit change
  return <OrbitControls onChange={() => invalidate()} />
}

// Any component that changes state must also invalidate
function ClickableBox() {
  const invalidate = useThree((s) => s.invalidate)
  const [color, setColor] = useState('blue')

  return (
    <mesh onClick={() => { setColor(c => c === 'blue' ? 'red' : 'blue'); invalidate() }}>
      <boxGeometry />
      <meshStandardMaterial color={color} />
    </mesh>
  )
}
```

Saves battery and GPU on mobile. Ideal for product pages and tools.

---

## Adaptive Quality with PerformanceMonitor

```tsx
import { useState } from 'react'
import { PerformanceMonitor, AdaptiveDpr, AdaptiveEvents } from '@react-three/drei'

function AdaptiveScene() {
  const [degraded, setDegraded] = useState(false)

  return (
    <Canvas dpr={[1, 2]} shadows performance={{ min: 0.5 }}>
      <PerformanceMonitor
        onIncline={() => setDegraded(false)}
        onDecline={() => setDegraded(true)}
        flipflops={3}          // after 3 flip-flops, settle on lower quality
        onFallback={() => setDegraded(true)}
      >
        <AdaptiveDpr pixelated />
        <AdaptiveEvents />
        <Scene simplified={degraded} />
      </PerformanceMonitor>
    </Canvas>
  )
}

function Scene({ simplified }: { simplified: boolean }) {
  return (
    <>
      <Environment preset={simplified ? 'apartment' : 'city'} />
      <mesh castShadow={!simplified}>
        <sphereGeometry args={[1, simplified ? 16 : 64, simplified ? 16 : 64]} />
        <meshStandardMaterial />
      </mesh>
      {!simplified && <Sparkles count={200} size={2} />}
    </>
  )
}
```

The `flipflops` prop prevents oscillation: after bouncing between quality levels N times, it locks to the lower tier.
