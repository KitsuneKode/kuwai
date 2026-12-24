hl.window_rule({
  name = "private-windows",
  match = { class = "^(org\\.telegram\\.desktop|signal|discord|Slack|org\\.keepassxc\\.KeePassXC)$" },
  no_screen_share = true,
})

hl.layer_rule({
  name = "private-notifications",
  match = { namespace = "^(swaync.*|notifications)$" },
  no_screen_share = true,
})
