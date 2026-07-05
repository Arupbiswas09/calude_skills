---
name: r3f
description: "React Three Fiber skill for declarative 3D in React. USE when building React apps with Three.js, using @react-three/fiber, drei, zustand with 3D, or the user mentions R3F, react-three, Canvas component, useFrame, useThree. Even if they just say 'React 3D' or 'declarative Three.js'. For vanilla Three.js, see threejs skill. For WebGPU/TSL, see webgpu-threejs-tsl skill."
metadata:
  author: jonathan
  version: "1.0.0"
---

# R3F Patterns

## Component Architecture

### Forwarding Refs

```tsx
import { forwardRef, useRef } from 'react'
import { useFrame } from '@react-three/fiber'
import * as THREE from 'three'

interface AnimatedBoxProps {
  color?: string
  speed?: number
}

const AnimatedBox = forwardRef<THREE.Mesh, AnimatedBoxProps>(
  ({ color = 'orange', speed = 1 }, ref) => {
    const innerRef = useRef<THREE.Mesh>(null!)
    const meshRef = (ref as React.MutableRefObject<THREE.Mesh>) || innerRef

    useFrame((_, delta) => {
      meshRef.current.rotation.y += delta * speed
    })

    return (
      <mesh ref={meshRef}>
        <boxGeometry />
        <meshStandardMaterial color={color} />
      </mesh>
    )
  }
)
```

### Custom Hooks for 3D Logic

```tsx
function useHover() {
  const [hovered, setHovered] = useState(false)

  const handlers = useMemo(() => ({
    onPointerOver: (e: ThreeEvent<PointerEvent>) => {
      e.stopPropagation()
      setHovered(true)
      document.body.style.cursor = 'pointer'
    },
    onPointerOut: () => {
      setHovered(false)
      document.body.style.cursor = 'auto'
    },
  }), [])

  return { hovered, handlers }
}

// Usage
function InteractiveMesh() {
  const { hovered, handlers } = useHover()
  return (
    <mesh {...handlers} scale={hovered ? 1.1 : 1}>
      <sphereGeometry />
      <meshStandardMaterial color={hovered ? 'hotpink' : 'gray'} />
    </mesh>
  )
}
```

---

## Scroll-Driven Animation

```tsx
import { ScrollControls, useScroll } from '@react-three/drei'
import { useFrame } from '@react-three/fiber'

function ScrollScene() {
  return (
    <Canvas>
      <ScrollControls pages={3} damping={0.25}>
        <ScrollContent />
      </ScrollControls>
    </Canvas>
  )
}

function ScrollContent() {
  const scroll = useScroll()
  const groupRef = useRef<THREE.Group>(null!)

  useFrame(() => {
    const offset = scroll.offset // 0 to 1

    // Rotate based on scroll
    groupRef.current.rotation.y = offset * Math.PI * 2

    // Move camera or objects
    groupRef.current.position.y = -offset * 10

    // Use scroll.range for section-based animations
    // range(start, span) returns 0-1 within that section
    const section1 = scroll.range(0, 1 / 3)
    const section2 = scroll.range(1 / 3, 1 / 3)
  })

  return <group ref={groupRef}>{/* Scene objects */}</group>
}
```

Scroll.curve() gives a bell curve (peaks in the middle of the range).
Scroll.visible() returns boolean — useful for toggling visibility.

---

## HTML Overlays

```tsx
import { Html } from '@react-three/drei'

function AnnotatedScene() {
  return (
    <group>
      <mesh position={[2, 1, 0]}>
        <sphereGeometry args={[0.5]} />
        <meshStandardMaterial color="blue" />

        <Html
          position={[0, 0.8, 0]}
          center
          distanceFactor={8}
          occlude              // hides when behind other objects
          transform            // makes HTML a 3D plane
          sprite               // always faces camera
          style={{
            background: 'rgba(0,0,0,0.8)',
            color: 'white',
            padding: '8px 12px',
            borderRadius: '4px',
            fontSize: '14px',
            whiteSpace: 'nowrap',
            pointerEvents: 'none',
          }}
        >
          Annotation Label
        </Html>
      </mesh>
    </group>
  )
}
```

Key props:
- `distanceFactor` — scales HTML with distance from camera
- `occlude` — raycasts to check if behind geometry (pass array of refs for specific occluders)
- `transform` — renders as a CSS3D plane in 3D space
- `sprite` — billboard mode, always faces camera
- `portal` — render into a different DOM container

---

## Responsive 3D

```tsx
import { useThree } from '@react-three/fiber'

function ResponsiveObject() {
  const viewport = useThree((s) => s.viewport)
  // viewport.width/height are in Three.js units at z=0

  return (
    <mesh scale={viewport.width / 5}>
      <planeGeometry />
      <meshBasicMaterial color="blue" />
    </mesh>
  )
}

// Responsive camera positioning
function ResponsiveCamera() {
  const size = useThree((s) => s.size)

  useFrame(({ camera }) => {
    // Pull camera back on narrow screens
    const isMobile = size.width < 768
    camera.position.z = isMobile ? 8 : 5
  })

  return null
}
```

---

## Instancing

For hundreds to thousands of similar objects. One draw call instead of N.

```tsx
import { useRef, useMemo } from 'react'
import { useFrame } from '@react-three/fiber'
import * as THREE from 'three'

const COUNT = 1000
const tempObject = new THREE.Object3D()

function Particles() {
  const meshRef = useRef<THREE.InstancedMesh>(null!)

  const positions = useMemo(() => {
    return Array.from({ length: COUNT }, () => ({
      x: (Math.random() - 0.5) * 20,
      y: (Math.random() - 0.5) * 20,
      z: (Math.random() - 0.5) * 20,
      speed: 0.5 + Math.random(),
    }))
  }, [])

  useFrame(({ clock }) => {
    const mesh = meshRef.current
    positions.forEach((p, i) => {
      tempObject.position.set(p.x, p.y + Math.sin(clock.elapsedTime * p.speed) * 0.5, p.z)
      tempObject.updateMatrix()
      mesh.setMatrixAt(i, tempObject.matrix)
    })
    mesh.instanceMatrix.needsUpdate = true
  })

  return (
    <instancedMesh ref={meshRef} args={[undefined, undefined, COUNT]}>
      <sphereGeometry args={[0.05, 8, 8]} />
      <meshStandardMaterial color="white" />
    </instancedMesh>
  )
}
```

Drei also provides `<Instances>` and `<Instance>` for a more declarative API:

```tsx
import { Instances, Instance } from '@react-three/drei'

function Trees() {
  return (
    <Instances limit={500}>
      <boxGeometry />
      <meshStandardMaterial color="green" />
      {treePositions.map((pos, i) => (
        <Instance key={i} position={pos} scale={[0.5, 2, 0.5]} />
      ))}
    </Instances>
  )
}
```

---

## Suspense & Lazy Loading

```tsx
import { Suspense, lazy } from 'react'
import { useGLTF, Preload, useProgress, Html } from '@react-three/drei'

// Preload critical models
useGLTF.preload('/models/hero.glb')

function Loader() {
  const { active, progress, errors, item, loaded, total } = useProgress()
  return (
    <Html center>
      <div style={{ color: 'white', fontSize: '1.5em' }}>
        {progress.toFixed(0)}%
      </div>
    </Html>
  )
}

function Scene() {
  return (
    <Canvas>
      <Suspense fallback={<Loader />}>
        <HeroModel />
        {/* Nested Suspense for secondary content */}
        <Suspense fallback={null}>
          <BackgroundDetails />
        </Suspense>
      </Suspense>
      {/* Preload everything that uses useLoader */}
      <Preload all />
    </Canvas>
  )
}
```

Pattern: use nested `<Suspense>` boundaries so critical content appears first while secondary assets load.

---

## Custom Post-Processing

```tsx
import { EffectComposer, Bloom, ChromaticAberration, Vignette } from '@react-three/postprocessing'
import { BlendFunction } from 'postprocessing'

function Effects() {
  return (
    <EffectComposer multisampling={4}>
      <Bloom
        luminanceThreshold={0.9}
        luminanceSmoothing={0.025}
        intensity={0.5}
      />
      <ChromaticAberration
        blendFunction={BlendFunction.NORMAL}
        offset={[0.0005, 0.0005]}
      />
      <Vignette darkness={0.5} offset={0.3} />
    </EffectComposer>
  )
}

// In Canvas:
<Canvas>
  <Scene />
  <Effects />
</Canvas>
```

Performance notes:
- `multisampling={0}` to disable MSAA (cheaper, use SMAA effect instead)
- Bloom is expensive — keep `luminanceThreshold` high to limit affected pixels
- Wrap in `React.memo` if effects don't change
- `@react-three/postprocessing` uses the `postprocessing` library (not Three's built-in passes) — much faster due to effect merging
