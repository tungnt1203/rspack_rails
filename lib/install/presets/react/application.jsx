// Entry point for rspack. Mounts the React component named by data-react-component:
// <%= react_component "Hello", name: "World" %>
import { createRoot } from "react-dom/client"
import Hello from "./components/Hello"

const components = { Hello }

document.querySelectorAll("[data-react-component]").forEach((element) => {
  const Component = components[element.dataset.reactComponent]
  const props = JSON.parse(element.dataset.reactProps || "{}")
  createRoot(element).render(<Component {...props} />)
})
