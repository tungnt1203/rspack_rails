// Entry point for rspack. Mounts the React component named by data-react-component:
// <%= react_component "Hello", name: "World" %>
import type { ComponentType } from "react"
import { createRoot } from "react-dom/client"
import Hello from "./components/Hello"

// eslint-disable-next-line @typescript-eslint/no-explicit-any
const components: Record<string, ComponentType<any>> = { Hello }

document.querySelectorAll<HTMLElement>("[data-react-component]").forEach((element) => {
  const Component = components[element.dataset.reactComponent ?? ""]
  if (!Component) return
  const props = JSON.parse(element.dataset.reactProps ?? "{}")
  createRoot(element).render(<Component {...props} />)
})
