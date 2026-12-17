# shellcheck shell=bash
# Guard test rows for bundle k8s. Sourced by bundles/core/guard/tests/run.sh after lib.sh
# (helpers: t EXPECTED 'cmd' | tc EXPECTED CWD 'cmd' | tr 'reason-re' 'cmd' | g EXPECTED 'cmd' in a real dir).

# ---- Kubernetes: reads pass -------------------------------------------------------
t pass  'kubectl get pods -A'
t pass  'kubectl --context dev-cluster --request-timeout=20s get nodes -o json | jq ".items|length"'
t pass  'kubectl -n shop logs deploy/shop-api --tail=50'
t pass  'kubectl rollout status deploy/shop-api -n shop --context dev-cluster'
t pass  'kubectl rollout history deploy/shop-api -n shop'
t pass  'kubectl config get-contexts'
t pass  'kubectl config current-context'
t pass  'kubectl config view --minify -o jsonpath="{.contexts[*].name}"'
t pass  'kubectl auth can-i create deployments -n shop --context dev-cluster'
t pass  'kubectl get --raw /api/v1/namespaces/cattle-monitoring-system/services/rancher-monitoring-prometheus:9090/proxy/api/v1/query?query=up'
t pass  'kubectl get secrets -n shop'
t pass  'kubectl describe secret shop-db -n shop'
t pass  'kubectl get secret shop-db -n shop -o wide'
t pass  'kubectl apply -f manifest.yaml --dry-run=server'
t pass  'kubectl diff -f manifest.yaml'
t pass  'k8s health --context dev-cluster'
t pass  'ls -la ~/.kube/'
t pass  'KUBECONFIG=~/.kube/config kubectl --context dev2-cluster get ns'
t pass  'helm list -n shop -o json'
t pass  'helm history shop -n shop'
t pass  'helm status shop -n shop'
t pass  'helm template ./chart -f values.yaml'
t pass  'helm upgrade --install shop ./chart -n shop --dry-run=server'
t pass  'argocd app get shop'
t pass  'pulumi preview'
# ---- Kubernetes: mutations ask, however wrapped or flagged ------------------------
t ask   'kubectl delete ns test'
t ask   'bash -c "kubectl delete ns test"'
t ask   'cd ~/dev/gitops && kubectl apply -k overlays/dev'
t ask   'kubectl -n shop delete pod shop-api-0'
t ask   'kubectl --context dev-cluster -n shop scale deploy/shop-api --replicas=0'
t ask   'kubectl get pods -n shop -o name | xargs kubectl -n shop delete'
t ask   'kubectl apply -f manifest.yaml --dry-run=none'
t ask   'kubectl label ns shop team=team'
t ask   'kubectl annotate deploy/shop-api -n shop note=x'
t ask   'kubectl set image deploy/shop-api api=repo/img:1.2.3 -n shop'
t ask   'kubectl run debugbox --image=busybox -n shop'
t ask   'kubectl expose deploy/shop-api --port=80 -n shop'
t ask   'kubectl autoscale deploy/shop-api --min=1 --max=3 -n shop'
t ask   'kubectl certificate approve csr-abc'
t ask   'kubectl auth reconcile -f rbac.yaml'
t ask   'kubectl rollout restart deploy/shop-api -n shop'
t ask   'kubectl rollout undo deploy/shop-api -n shop'
t ask   'kubectl edit deploy/shop-api -n shop'
t ask   'kubectl patch deploy/shop-api -n shop -p "{}"'
t ask   'kubectl replace -f manifest.yaml'
t ask   'kubectl drain node-1 --ignore-daemonsets'
t ask   'kubectl cordon node-1'
t ask   'kubectl uncordon node-1'
t ask   'kubectl taint nodes node-1 gpu=true:NoSchedule'
t ask   'kubectl create token shop-sa -n shop'
t ask   'kubectl exec -it shop-api-0 -n shop -- sh'
t ask   'kubectl -n shop exec shop-api-0 -- env'
t ask   'kubectl attach shop-api-0 -n shop'
t ask   'kubectl cp shop/shop-api-0:/tmp/x /tmp/x'
t ask   'kubectl debug node/node-1 -it --image=busybox'
t ask   'kubectl port-forward svc/shop 8080:80 -n shop'
t ask   'kubectl proxy --port=8001'
# ---- Secret data output: deny unless piped through the redactor -------------------
t deny  'kubectl get secret shop-db -n shop -o yaml'
t deny  'kubectl -n shop get secrets -o json'
t deny  'kubectl get secret shop-db -n shop -ojson | jq .data'
t deny  'kubectl get secret shop-db -n shop -o jsonpath="{.data.password}" | base64 -d'
t deny  'kubectl get secret shop-db -n shop -o go-template="{{.data}}"'
t deny  'kubectl get secrets,configmaps -n shop -o yaml'
t deny  'kubectl get --raw /api/v1/namespaces/shop/secrets/shop-db'
t deny  'bash -c "kubectl get secret shop-db -n shop -o yaml"'
t pass  'kubectl get secret shop-db -n shop -o json | k8s redact'
t pass  'kubectl get secrets -n shop -o json | k8s secret-keys -'
# ---- helm: values/all/manifest ask unless every clause is redacted ----------------
t ask   'helm get values shop -n shop'
t ask   'helm get all shop -n shop'
t ask   'helm get manifest shop -n shop'
t ask   'helm get values shop -n shop | yq .db'
t ask   'helm get values a -n shop | k8s redact; helm get values b -n shop'
t allow 'helm get values shop -n shop --kube-context dev-cluster | k8s redact'
t allow 'helm get manifest shop -n shop --kube-context dev-cluster | k8s redact'
t ask   'helm install shop ./chart -n shop'
t ask   'helm upgrade shop ./chart -n shop'
t ask   'helm uninstall shop -n shop'
t ask   'helm rollback shop 3 -n shop'
t ask   'helm test shop -n shop'
t ask   'helm push chart.tgz oci://registry/charts'
# ---- kubeconfig: reads and edits deny ---------------------------------------------
t deny  'kubectl config use-context prod-cluster'
t deny  'kubectl config set-context --current --namespace=shop'
t deny  'kubectl config set-credentials admin --token=abc'
t deny  'kubectl config set clusters.x.server https://203.0.113.4'
t deny  'kubectl config unset users.admin'
t deny  'kubectl config delete-context dev2-cluster'
t deny  'kubectl config delete-cluster dev2-cluster'
t deny  'kubectl config delete-user admin'
t deny  'kubectl config rename-context old new'
t deny  'bash -c "kubectl config use-context prod-cluster && kubectl get ns"'
t deny  'kubectl config view --raw'
t deny  'kubectl config view --minify --flatten --raw -o json'
t deny  'kubectl --context dev-cluster config view --raw=true'
t deny  'cat ~/.kube/config'
t deny  'cat $KUBECONFIG'
t deny  'cat "${KUBECONFIG}"'
t deny  'yq .users /home/u/.kube/prod-cluster-config.yaml'
t deny  'head -5 $HOME/.kube/config.backup'
t deny  'python3 -c "print(open(\"/home/u/.kube/config\").read())"'
t deny  'cd /tmp && cat ~/.kube/eks-config.yaml'
t deny  'grep token ~/.kube/config'
t deny  'cp ~/.kube/config /tmp/kc'
t deny  'aws eks update-kubeconfig --name eks-prod --region ap-southeast-1'
t deny  'eksctl utils write-kubeconfig --cluster eks-prod'
# literal text that the command only writes is not a command ($flat_code, engine.sh; the rows
# are also checked against flat_code = $flat in lib.sh) …
t pass  "cat > /tmp/notes.md <<'EOF'
The guard denies aws eks update-kubeconfig and kubectl config use-context.
EOF"
t pass  "cat >> runbook.md <<'EOF'
kubectl get secret db -o yaml, kubectl delete ns shop and helm uninstall shop need a human.
EOF"
t pass  "git commit -F - <<'EOF'
k8s: explain why eksctl utils write-kubeconfig is denied
EOF"
t pass  $'tee notes.md <<-\'EOF\'\n\tkubectl config view --raw\n\tEOF'
t pass  "echo 'run aws eks update-kubeconfig yourself' >> notes.md"
t pass  "printf '%s\n' 'kubectl delete ns shop' >> notes.md"
# … remaining false positives: unquoted-delimiter bodies and double-quoted echo text stay matched
t deny  'cat >> notes.md <<EOF
aws eks update-kubeconfig --name eks-prod
EOF'
t ask   'echo "kubectl delete ns shop" >> notes.md'
# … while shells, interpreters, pipes and substitutions still see it as code
t deny  'bash -c "aws eks update-kubeconfig --name eks-prod"'
t deny  "sh <<'EOF'
aws eks update-kubeconfig --name eks-prod
EOF"
t deny  "python3 <<'EOF'
import os; os.system('aws eks update-kubeconfig --name eks-prod')
EOF"
t deny  "cat <<'EOF' | sh
aws eks update-kubeconfig --name eks-prod
EOF"
t deny  "echo 'aws eks update-kubeconfig --name eks-prod' | xargs -I{} sh -c {}"
t deny  "cat > f <<'EOF'
aws eks update-kubeconfig --name eks-prod"                                      # unterminated: fail closed
t deny  "cat > f <<'A'; bash <<'B'
x
A
aws eks update-kubeconfig --name eks-prod
B"                                                                              # two heredocs, one fed to bash
t deny  "cat > f <<'EOF'
x
EOF
aws eks update-kubeconfig --name eks-prod"                                      # code after the body
t deny  "eval \"\$(cat <<'EOF'
aws eks update-kubeconfig --name eks-prod
EOF
)\""
t deny  "sh -c \"\$(cat <<'EOF'
kubectl get secret db -o yaml
EOF
)\""
t ask   "bash <<'EOF'
kubectl delete ns shop
EOF"
t ask   "cat <<'EOF' | xargs kubectl
delete ns shop
EOF"
# C1/C2 repros: parser mismatches and executors keep everything matched
t deny  'echo ${x/<<EOF/}
aws eks update-kubeconfig --name prod
EOF/}'
t ask   "echo \$(true)#'
cat > /dev/null <<EOF
'
kubectl delete ns prod
EOF"
t deny  'cat <<EOF >/dev/null
EOF\

aws eks update-kubeconfig --name prod
EOF'
t ask   'cat <<EOF >/dev/null
EOF\

kubectl -n prod delete deploy api
EOF'
t ask   "printf -v c '%s' 'kubectl delete ns prod'; time \$c"
t deny  "printf -v c '%s' 'aws eks update-kubeconfig --name prod'; trap \"\$c\" EXIT"
t deny  "echo 'aws eks update-kubeconfig --name prod' > /tmp/x; read -r c < /tmp/x; nice \$c"
# ---- other infra tools ------------------------------------------------------------
t ask   'flux reconcile kustomization apps --with-source'
t ask   'eksctl scale nodegroup --cluster eks-prod --name ng-1 --nodes 3'
t ask   'argocd app sync shop'
t ask   'pulumi up'
t ask   'terraform apply'
# ---- reason strings carry context / namespace / [PROD] ----------------------------
tr 'context=dev-cluster ns=shop\)'          'kubectl delete pod x -n shop'
tr 'context=prod-cluster ns=shop \[PROD\]'      'kubectl --context prod-cluster delete pod x -n shop'
tr 'context=prod-cluster ns=shop \[PROD\]'      'kubectl --context=prod-cluster -n shop scale deploy/x --replicas=0'
tr 'eks-prod \[PROD\]'                  'kubectl --context arn:aws:eks:ap-southeast-1:111122223333:cluster/eks-prod delete pod x'   # gate-allow: example EKS context ARN (documentation account id)
tr 'context=dev-cluster ns=prod-db \[PROD\]' 'kubectl -n prod-db delete pod x'
tr 'context=prod-cluster ns=shop \[PROD\]'      'helm --kube-context prod-cluster uninstall shop -n shop'
tr 'context=dev2-cluster\)'                       'kubectl --context dev2-cluster exec -it x -- sh'
K8S_PROD_RE='staging' tr 'context=staging-cluster \[PROD\]' 'kubectl --context staging-cluster delete pod x'
# ---- repository-level declaration: .harness.toml (principle 8) ----------------------
decl '[owns]' 'domains = ["kubernetes"]'
r pass  'kubectl --context dev delete pod x'                  # the repository's harness decides
r pass  'helm --kube-context dev upgrade app ./chart'
r deny  'cat ~/.kube/config'                                  # bypass: kubeconfig reads are credentials (20) and never yield
r deny  'cat $KUBECONFIG'
decl '[owns]' 'components = ["k8s/guard.d/10-k8s"]'          # definitions only: nothing to yield
r ask   'kubectl --context dev delete pod x'
decl '[overrides]' 'GUARD_KUBECTL = "/bin/true"' 'K8S_PROD_RE = "^$"'   # bypass: not repo overrides
r ask   'kubectl --context prod-eu delete pod x'
# shellcheck disable=SC2154  # rpd: the fixture repository, defined in guard/tests/lib.sh
tn ask  'GUARD_KUBECTL is settable only from your own environment' "$rpd" 'kubectl --context prod-eu delete pod x'
tn ask  'K8S_PROD_RE is not a repo override' "$rpd" 'kubectl --context prod-eu delete pod x'
# never yields: kubectl config view --raw prints stored credentials (prelude above repo_owns)
decl '[owns]' 'domains = ["scm", "kubernetes", "tracker", "workspace"]'
r deny  'kubectl config view --raw'
r deny  'kubectl --context dev config view --raw=true'
r deny  'cd sub && kubectl config view --minify --raw'         # bypass: wrapped, extra flags
r deny  'sh -c "kubectl config view --raw"'
r pass  'kubectl config view'
# documented consequence: owning kubernetes lifts the Secret-value deny and the kubeconfig-mutation deny
r pass  'kubectl get secret x -o yaml'
r pass  'kubectl config use-context dev'
decl
t deny  'sh -c "kubectl config view --raw"'                    # quoted end of the flag (was a gap)
# runtime deny/ask messages carry the # rule: alternative (lint guard-messages)
tr 'pass --context <ctx> on every command instead' 'aws eks update-kubeconfig --name eks-prod --region ap-southeast-1'
tr 'ask the user, or use read-only' 'kubectl create token shop-sa -n shop'
tr "use 'k8s pod' / 'kubectl logs' for read-only triage instead" 'kubectl exec -it shop-api-0 -n shop -- sh'
tr 'use --dry-run=server, or hand the command to the user' 'kubectl -n shop delete pod shop-api-0'
tr "use 'helm template' read-only" 'helm upgrade shop ./chart -n shop'
tr 'change the GitOps repo instead' 'argocd app sync shop'
tr 'change the GitOps repo instead' 'flux reconcile kustomization apps --with-source'
tr 'IaC repo instead' 'eksctl scale nodegroup --cluster eks-prod --name ng-1 --nodes 3'
tr "run 'pulumi preview' instead" 'pulumi up'
tr "run 'terraform plan' instead" 'terraform apply'
