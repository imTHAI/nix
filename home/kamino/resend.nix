{ config, ... }: {
  # Resend API key (full access) for the listcrush inbound mail pipeline: webhook
  # state, received emails, replay after an outage. Local use only, the Edge
  # Functions have their own key in the Supabase secrets.
  #   curl -H "Authorization: Bearer $(cat ~/.config/resend/token)" https://api.resend.com/webhooks
  sops.secrets."resend_token" = {
    sopsFile = ../../secrets/kamino/resend.yaml;
    key = "token";
    path = "${config.home.homeDirectory}/.config/resend/token";
  };
}
