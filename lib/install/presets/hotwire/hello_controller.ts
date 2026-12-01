import { Controller } from "@hotwired/stimulus"

// <div data-controller="hello"></div>
export default class extends Controller {
  connect(): void {
    this.element.textContent = "Hello World!"
  }
}
