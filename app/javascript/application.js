import { Turbo } from "@hotwired/turbo-rails"
import "controllers"
import { toggleSidebar } from "klods-js"

// A button can't be pressed twice while it's saving, but it isn't really disabled, as the keyboard would lose its place.
Turbo.config.forms.submitter = "aria-disabled"

document.addEventListener("click", (e) => {
  const toggle = e.target.closest(".klods-sidebar-toggle")
  if (toggle) toggleSidebar(toggle)
})
