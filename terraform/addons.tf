resource "helm_release" "argocd" {
  name             = "argocd"
  repository       = "https://argoproj.github.io/argo-helm"
  chart            = "argo-cd"
  namespace        = "argocd"
  create_namespace = true
  version          = "7.7.10"

  # تشغيل السيرفر بدون TLS داخلي لتسهيل الوصول أو الربط مع Ingress
  set {
    name  = "server.extraArgs"
    value = "{--insecure}"
  }

  depends_on = [module.eks]
}