# If you come from bash you might have to change your $PATH.
# export PATH=$HOME/bin:/usr/local/bin:$PATH

# Path to your oh-my-zsh installation.
export ZSH="$HOME/.oh-my-zsh"

# Set name of the theme to load --- if set to "random", it will
# load a random theme each time oh-my-zsh is loaded, in which case,
# to know which specific one was loaded, run: echo $RANDOM_THEME
# See https://github.com/ohmyzsh/ohmyzsh/wiki/Themes
ZSH_THEME="robbyrussell"

# Set list of themes to pick from when loading at random
# Setting this variable when ZSH_THEME=random will cause zsh to load
# a theme from this variable instead of looking in $ZSH/themes/
# If set to an empty array, this variable will have no effect.
# ZSH_THEME_RANDOM_CANDIDATES=( "robbyrussell" "agnoster" )

# Uncomment the following line to use case-sensitive completion.
# CASE_SENSITIVE="true"

# Uncomment the following line to use hyphen-insensitive completion.
# Case-sensitive completion must be off. _ and - will be interchangeable.
# HYPHEN_INSENSITIVE="true"

# Uncomment one of the following lines to change the auto-update behavior
# zstyle ':omz:update' mode disabled  # disable automatic updates
# zstyle ':omz:update' mode auto      # update automatically without asking
# zstyle ':omz:update' mode reminder  # just remind me to update when it's time

# Uncomment the following line to change how often to auto-update (in days).
# zstyle ':omz:update' frequency 13

# Uncomment the following line if pasting URLs and other text is messed up.
# DISABLE_MAGIC_FUNCTIONS="true"

# Uncomment the following line to disable colors in ls.
# DISABLE_LS_COLORS="true"

# Uncomment the following line to disable auto-setting terminal title.
# DISABLE_AUTO_TITLE="true"

# Uncomment the following line to enable command auto-correction.
# ENABLE_CORRECTION="true"

# Uncomment the following line to display red dots whilst waiting for completion.
# You can also set it to another string to have that shown instead of the default red dots.
# e.g. COMPLETION_WAITING_DOTS="%F{yellow}waiting...%f"
# Caution: this setting can cause issues with multiline prompts in zsh < 5.7.1 (see #5765)
# COMPLETION_WAITING_DOTS="true"

# Uncomment the following line if you want to disable marking untracked files
# under VCS as dirty. This makes repository status check for large repositories
# much, much faster.
# DISABLE_UNTRACKED_FILES_DIRTY="true"

# Uncomment the following line if you want to change the command execution time
# stamp shown in the history command output.
# You can set one of the optional three formats:
# "mm/dd/yyyy"|"dd.mm.yyyy"|"yyyy-mm-dd"
# or set a custom format using the strftime function format specifications,
# see 'man strftime' for details.
# HIST_STAMPS="mm/dd/yyyy"

# Would you like to use another custom folder than $ZSH/custom?
# ZSH_CUSTOM=/path/to/new-custom-folder

# Which plugins would you like to load?
# Standard plugins can be found in $ZSH/plugins/
# Custom plugins may be added to $ZSH_CUSTOM/plugins/
# Example format: plugins=(rails git textmate ruby lighthouse)
# Add wisely, as too many plugins slow down shell startup.
plugins=(
git
aws
docker
docker-compose
fzf
helm
kubectl
kubectx
pip
pipenv
python
# ssh-agent
terraform
gcloud
zsh-autosuggestions
)

source $ZSH/oh-my-zsh.sh

# User configuration

# export MANPATH="/usr/local/man:$MANPATH"

# You may need to manually set your language environment
# export LANG=en_US.UTF-8

# Preferred editor for local and remote sessions
# if [[ -n $SSH_CONNECTION ]]; then
#   export EDITOR='vim'
# else
#   export EDITOR='mvim'
# fi

# Compilation flags
# export ARCHFLAGS="-arch x86_64"

# Set personal aliases, overriding those provided by oh-my-zsh libs,
# plugins, and themes. Aliases can be placed here, though oh-my-zsh
# users are encouraged to define aliases within the ZSH_CUSTOM folder.
# For a full list of active aliases, run `alias`.
#
# Example aliases
# alias zshconfig="mate ~/.zshrc"
# alias ohmyzsh="mate ~/.oh-my-zsh"

eval "$(starship init zsh)"

[ -f ~/.fzf.zsh ] && source ~/.fzf.zsh

alias ssh="ssh -A"
command -v helm >/dev/null && source <(helm completion zsh)
command -v kustomize >/dev/null && source <(kustomize completion zsh)
command -v velero >/dev/null && source <(velero completion zsh)
[[ -s /etc/profile.d/autojump.zsh ]] && source /etc/profile.d/autojump.zsh

preexec() {
	RED='\033[0;31m'
	NC='\033[0m' # No Color
	if [[ "$AWS_PROFILE" == *"prod"* ]]; then
		printf "${RED}**** AWS is PROD ****${NC}\n"
	fi
}

# Update all git repositories in Documents directory to main branch and pull latest changes
function git-update-all() {
  echo "Updating all repos"
  for i in $(ls $HOME/Documents);
    do
      if [ -f "$HOME/Documents/$i/Pipfile" ]; then
        continue
      fi
      if [ -d "$HOME/Documents/$i/.git" ]; then
        cd "$HOME/Documents/$i" && git checkout main && git pull
        cd -
      fi
    done
}

# Login to AWS SSO
function sso() {
  aws sso login
}

# Select AWS region using fzf fuzzy finder
function region() {
  REGIONS="ca-central-1\nus-east-1\nus-east-2\nus-west-1\nus-west-2"
  export AWS_REGION=$(echo $REGIONS|fzf --height 40%)
}

# Find AWS profile names from config file, optionally filtered by argument
function findprof() {
  PROF=""
  if [ -n "$1" ]
  then
    PROF=$(cat ~/.aws/config | grep profile | grep $1 | sed 's/\[//' | sed 's/\]//' | sed 's/profile //')
  else
    PROF=$(cat ~/.aws/config | grep profile | sed 's/\[//' | sed 's/\]//' | sed 's/profile //')
  fi
  echo $PROF
}

# Set AWS profile environment variable, using fzf to select if no argument provided
function setprof() {
  if [ -n "$1" ]
  then
    export AWS_PROFILE=$1
  else
    #read IN
    #export AWS_PROFILE=$IN
    export AWS_PROFILE=$(findprof|fzf --height 40%)
  fi
}

# List all EKS clusters in the current AWS account
function eks-list() {
  aws eks list-clusters --no-cli-pager | jq -r ".clusters[]"
}


# Force delete a Kubernetes namespace by removing finalizers
function kill-ns() {
  NAMESPACE=$1
  kubectl proxy &
  kubectl get namespace $NAMESPACE -o json |jq '.spec = {"finalizers":[]}' > temp.json
  curl -k -H "Content-Type: application/json" -X PUT --data-binary @temp.json 127.0.0.1:8001/api/v1/namespaces/$NAMESPACE/finalize
  sleep 1
  rm -f temp.json
  killall kubectl
}

# Commit changes with branch name prefix and custom message
function git-commit(){
  B=$(git rev-parse --abbrev-ref HEAD)
  git commit -am "$B"_"$1"
}

# Generate random password of specified length and copy to clipboard
function genpwd(){
  tr -dc 'A-Za-z0-9!"#$%&'\''()*+,-./:;<=>?@[\]^_`{|}~' </dev/urandom | head -c $1 | xclip -selection clipboard
}

# Turn an arbitrary string into a GitHub-safe branch name.
# Allowed: letters, digits, '.', '_', '-', '/'. Drops '..', '@{', leading dots,
# trailing dots, and '.lock' path segments. Caps the name at 200 characters.
function _git_linear_sanitize_branch() {
  local raw="$1" part out=""
  [[ -z "$raw" ]] && return 0

  raw=$(printf '%s' "$raw" | LC_ALL=C tr -c 'A-Za-z0-9._/-' '_')
  while [[ "$raw" == *..* ]]; do raw="${raw//../.}"; done
  while [[ "$raw" == *__* ]]; do raw="${raw//__/_}"; done
  while [[ "$raw" == *'//'* ]]; do
    raw="${raw%%//*}/${raw#*//}"
  done

  local -a parts
  parts=("${(@s:/:)raw}")
  for part in "${parts[@]}"; do
    while [[ "$part" == .* ]]; do part="${part#.}"; done
    while [[ "$part" == _* ]]; do part="${part#_}"; done
    while [[ "$part" == -* ]]; do part="${part#-}"; done
    while [[ "$part" == *.lock ]]; do part="${part%.lock}"; done
    while [[ "$part" == *. ]]; do part="${part%.}"; done
    while [[ "$part" == *_ ]]; do part="${part%_}"; done
    while [[ "$part" == *- ]]; do part="${part%-}" ; done
    [[ -z "$part" || "$part" == "@" || "$part" == "." ]] && continue
    if [[ -n "$out" ]]; then
      out+="/$part"
    else
      out="$part"
    fi
  done

  if (( $#out > 200 )); then
    out=$(_git_linear_sanitize_branch "${out[1,200]}")
  fi

  printf '%s' "$out"
}

# Create git branch from Linear issue using fzf to select from assigned issues.
# The proposed name is sanitized for GitHub, then opened for editing before checkout.
function git-linear(){
  source $HOME/.linear
  ALL_ISSUES="[]"
  CURSOR=""
  
  # Paginate through all assigned issues
  while true; do
    if [[ -z "$CURSOR" ]]; then
      QUERY='{ "query": "query { viewer { assignedIssues(first: 50) { pageInfo { hasNextPage endCursor } nodes { identifier title state { type } } } } }" }'
    else
      QUERY="{\"query\": \"query { viewer { assignedIssues(first: 50, after: \\\"$CURSOR\\\") { pageInfo { hasNextPage endCursor } nodes { identifier title state { type } } } } }\"}"
    fi
    
    RESPONSE=$(curl -s \
      -X POST \
      -H "Content-Type: application/json" \
      -H "Authorization: $API_KEY" \
      --data "$QUERY" \
      https://api.linear.app/graphql)
    
    # Check for errors in response
    if echo "$RESPONSE" | jq -e '.errors' > /dev/null 2>&1; then
      echo "Error from Linear API:" >&2
      echo "$RESPONSE" | jq '.errors' >&2
      return 1
    fi
    
    # Extract nodes array from this page and merge with all issues
    PAGE_ISSUES=$(echo "$RESPONSE" | jq '.data.viewer.assignedIssues.nodes // []')
    if [[ -n "$PAGE_ISSUES" ]] && [[ "$PAGE_ISSUES" != "null" ]] && [[ "$PAGE_ISSUES" != "[]" ]]; then
      ALL_ISSUES=$(echo "$ALL_ISSUES" "$PAGE_ISSUES" | jq -s 'add')
    fi
    
    # Check if there are more pages
    HAS_NEXT=$(echo "$RESPONSE" | jq -r '.data.viewer.assignedIssues.pageInfo.hasNextPage // false')
    if [[ "$HAS_NEXT" != "true" ]]; then
      break
    fi
    
    # Get cursor for next page
    CURSOR=$(echo "$RESPONSE" | jq -r '.data.viewer.assignedIssues.pageInfo.endCursor // ""')
    if [[ -z "$CURSOR" ]] || [[ "$CURSOR" == "null" ]]; then
      break
    fi
  done
  
  # Filter out completed and canceled issues, sanitize each name for the picker
  RAW_ISSUES=$(echo "$ALL_ISSUES" | jq -r '.[] | select((.state.type != "completed") and (.state.type != "canceled")) | "\(.identifier)/\(.title | gsub("\n"; " "))"')
  MY_ISSUES=""
  while IFS= read -r line; do
    [[ -z "$line" ]] && continue
    local_branch=$(_git_linear_sanitize_branch "$line")
    [[ -n "$local_branch" ]] && MY_ISSUES+="${local_branch}"$'\n'
  done <<< "$RAW_ISSUES"

  BRANCH=$(printf '%s' "$MY_ISSUES" | fzf)
  if [[ -z "$BRANCH" ]]; then
    echo "No branch selected"
    return
  fi

  # Prefill the sanitized name. Enter accepts it. If an edit is still invalid,
  # it is sanitized again and shown for another pass.
  while true; do
    vared -p 'Branch: ' BRANCH || return
    edited="$BRANCH"
    BRANCH=$(_git_linear_sanitize_branch "$BRANCH")
    if [[ -z "$BRANCH" ]]; then
      echo "Branch name is empty after sanitizing"
      return 1
    fi
    if [[ "$BRANCH" == "$edited" ]]; then
      break
    fi
    echo "Sanitized to: $BRANCH"
  done

  # Check if branch already exists
  if git show-ref --verify --quiet "refs/heads/$BRANCH"; then
    ANS=$(echo "yes\nno" | fzf --prompt "Branch '$BRANCH' already exists, checkout anyways?")
    if [[ $ANS == "yes" ]]; then
      git checkout "$BRANCH"
    else
      return
    fi
  else
    git checkout -b "$BRANCH"
  fi
}

alias git-clear-branches="git branch | grep -v \* | grep -v main | xargs git branch -D"
alias src="source ~/.zshrc"
alias srce="cursor ~/.zshrc"
alias git-ls="git branch --list | xargs echo | sed 's/ /\n/g'"
alias kubectl-taints="kubectl get nodes -o custom-columns=NAME:.metadata.name,TAINTS:.spec.taints --no-headers"
alias git-update="git checkout main && git pull"
alias tf="terraform"
alias tg="terragrunt"
alias kubeclt="kubectl"
alias kuebctl="kubectl"
alias kubetl="kubectl"
alias kuberclt="kubectl"
alias kubectl-del-not-running="kubectl get pods --no-headers | grep -v Running  | awk '{print \$1}' | xargs -I{} kubectl delete pod --force {}"
alias stamp="gawk '{ print strftime(), \$0 }'"
alias start="dev; sso; warp-cli connect"
alias cdd="cd ~/Documents"
alias kdev="kubectl --context aws-dev"
alias kstga="kubectl --context aws-stg-a"
alias kstgb="kubectl --context aws-stg-b"
alias kproda="kubectl --context aws-prod-a"
alias kprodb="kubectl --context aws-prod-b"
alias kinfra="kubectl --context aws-infra"
alias sdev="stern --context aws-dev"
alias sstga="stern --context aws-stg-a"
alias sstgb="stern --context aws-stg-b"
alias sproda="stern --context aws-prod-a"
alias sprodb="stern --context aws-prod-b"
alias kubectl="kubecolor"
alias pre-branch='pre-commit run --files $(git diff --name-only $(git symbolic-ref refs/remotes/origin/HEAD --short) | xargs)'
alias kubectl-taints="kubectl get nodes -o custom-columns=NAME:.metadata.name,TAINTS:.spec.taints"
alias git-rebase="git fetch origin --prune && git rebase origin/main"

export BROWSER=/usr/lib/firefox/firefox
export PATH="${KREW_ROOT:-$HOME/.krew}/bin:$HOME/go/bin:$PATH"
export AWS_REGION=ca-central-1
export KUBE_EDITOR=vim

compdef kubecolor=kubectl

# Created by `pipx` on 2024-09-03 13:22:32
export PATH="$PATH:$HOME/.local/bin"

# Run kubectl command across all available contexts
function kall() {
  local cmd=("$@")
  local contexts
  contexts=(${(f)"$(kubectl config get-contexts -o name)"})
  for ctx in "${contexts[@]}"; do
    echo "=== Context: $ctx ==="
    kubectl --context "$ctx" "${cmd[@]}"
    echo
  done
}

function kubectl-newnode(){
  kubectl get nodes -o json \
  | jq -r '.items | sort_by(.metadata.creationTimestamp) | reverse | .[].metadata.name' \
  | xargs -r kubectl get nodes -o wide --no-headers
}

# Create directory and change into it
function mkdircd
{
  command mkdir $1 && cd $1
}

# Force delete all pods running on a specific node
function kubectl-delete-pod-on-node
{
  kubectl get pods -A --field-selector spec.nodeName=$1 -o wide | awk 'NR>1 {print "kubectl delete pod " $2 " -n " $1 " --grace-period=0 --force"}' | sh
}

# Assume AWS IAM role and set temporary credentials as environment variables
function assume_role(){
  OUT=$(aws sts assume-role --role-arn arn:aws:iam::"$1":role/"$2" --role-session-name gab-cli);\
  export AWS_ACCESS_KEY_ID=$(echo $OUT | jq -r '.Credentials''.AccessKeyId');\
  export AWS_SECRET_ACCESS_KEY=$(echo $OUT | jq -r '.Credentials''.SecretAccessKey');\
  export AWS_SESSION_TOKEN=$(echo $OUT | jq -r '.Credentials''.SessionToken');
}

# Unset AWS temporary credentials environment variables
function unset_role(){
  unset AWS_ACCESS_KEY_ID
  unset AWS_SECRET_ACCESS_KEY
  unset AWS_SESSION_TOKEN
}


# Show which nodepool each pod in a namespace is running on
function kubectl-nodepool(){
  declare -A pools; \
  kubectl get nodes -o=custom-columns=NAME:.metadata.name,POOL:.metadata.labels.'karpenter\.sh/nodepool' --no-headers | while read n p; do pools[$n]=$p; done; \
  printf "%-40s %-45s %-30s\n" "NAMESPACE" "POD" "NODEPOOL"; \
  kubectl get pods -n $1 -o=custom-columns=NS:.metadata.namespace,POD:.metadata.name,NODE:.spec.nodeName --no-headers | while read ns p n; do \
    if [[ "$n" != "<none>" ]]; then \
      printf "%-40s %-45s %-30s\n" "$ns" "$p" "${pools[$n]:-<none>}"; \
    fi; \
  done
}

# Drain and force delete pods from all not-ready nodes in parallel
function kubectl-drain-not-ready(){
  local GREEN='\033[0;32m'
  local NC='\033[0m' # No Color
  
  echo "${GREEN}Finding nodes that are not ready...${NC}"
  local not_ready_nodes=(${(f)"$(kubectl get nodes --no-headers | grep NotReady | awk '{print $1}')"})
  
  if [[ ${#not_ready_nodes[@]} -eq 0 ]]; then
    echo "${GREEN}No not-ready nodes found.${NC}"
    return 0
  fi
  
  echo "${GREEN}Found not-ready nodes: ${not_ready_nodes[*]}${NC}"
  echo "${GREEN}Starting parallel drain operations...${NC}"
  
  # Start all drain operations in background
  local drain_pids=()
  for node in "${not_ready_nodes[@]}"; do
    echo "${GREEN}Starting drain for node: $node${NC}"
    kubectl drain "$node" --force --ignore-daemonsets --delete-emptydir-data &
    drain_pids+=($!)
  done
  
  echo "${GREEN}Waiting 60 seconds for pods to be evicted...${NC}"
  sleep 60
  
  echo "${GREEN}Starting parallel pod deletion operations...${NC}"
  # Start all pod deletion operations in background
  local delete_pids=()
  for node in "${not_ready_nodes[@]}"; do
    echo "${GREEN}Force deleting remaining pods on node: $node${NC}"
    kubectl get pods -A --field-selector spec.nodeName="$node" -o jsonpath='{range .items[*]}{.metadata.namespace}{" "}{.metadata.name}{"\n"}{end}' | while read namespace podname; do
      kubectl delete pod "$podname" -n "$namespace" --force --grace-period=0 2>/dev/null
    done &
    delete_pids+=($!)
  done
  
  echo "${GREEN}Waiting for all background jobs to complete...${NC}"
  # Wait for all background processes to finish
  local all_pids=(${drain_pids[@]} ${delete_pids[@]})
  for pid in "${all_pids[@]}"; do
    wait $pid
  done
  
  echo "${GREEN}Drain operation completed for all not-ready nodes.${NC}"
}

# List all custom functions in fuzzy finder and output selected function name
function list-functions() {
  local zshrc_file="$HOME/.zshrc"
  local functions=()
  local prev_line=""
  local prev_prev_line=""
  
  # Read the .zshrc file and extract function names with their comments
  while IFS= read -r line; do
    # Check if this line is a function definition
    if [[ "$line" =~ ^function[[:space:]]+([a-zA-Z0-9_-]+) ]]; then
      # Extract function name using sed to avoid pattern issues
      local func_name=$(echo "$line" | sed 's/^function[[:space:]]*//' | sed 's/[[:space:]]*([[:space:]]*.*//' | sed 's/[[:space:]]*{.*//')
      
      # Look for comment in previous line or line before that (in case of empty lines)
      local comment=""
      if [[ "$prev_line" =~ ^[[:space:]]*# ]]; then
        # Extract everything after the # character
        comment="${prev_line#*#}"
      elif [[ "$prev_prev_line" =~ ^[[:space:]]*# ]]; then
        # Extract everything after the # character
        comment="${prev_prev_line#*#}"
      fi
      
      # Remove leading whitespace from comment
      if [[ -n "$comment" ]]; then
        comment=$(echo "$comment" | sed 's/^[[:space:]]*//')
      fi
      
      # Add to functions array
      if [[ -n "$comment" ]]; then
        functions+=("$func_name // $comment")
      else
        functions+=("$func_name // No description available")
      fi
    fi
    
    # Store current line as previous for next iteration
    prev_prev_line="$prev_line"
    prev_line="$line"
  done < "$zshrc_file"
  
  # Sort functions alphabetically and format with consistent alignment
  local formatted_functions=()
  for func_entry in "${functions[@]}"; do
    local func_name=$(echo "$func_entry" | cut -d' ' -f1)
    local comment=$(echo "$func_entry" | cut -d'/' -f3- | sed 's/^[[:space:]]*//')
    
    # Format with consistent spacing (pad function name to 30 characters)
    local padded_name=$(printf "%-30s" "$func_name")
    formatted_functions+=("$padded_name // $comment")
  done
  
  # Sort alphabetically by function name (reverse order)
  local sorted_functions=(${(O)formatted_functions})
  
  local selected=$(printf '%s\n' "${sorted_functions[@]}" | fzf --height 40% --prompt "Select function: ")
  
  if [[ -n "$selected" ]]; then
    local function_name=$(echo "$selected" | cut -d' ' -f1 | sed 's/[[:space:]]*$//')
    echo "Executing: $function_name"
    eval "$function_name"
  fi
}

kubectl-superdrain(){
  #kubectl delete node $1 --grace-period=0 --force &
  kubectl delete pods --all-namespaces \
  --field-selector spec.nodeName=$1 \
  --grace-period=0 \
  --force
}

nodepool_summary() {
  local show_pods=false
  local nodepool_name=""
  
  # Parse arguments - simpler approach
  while [[ $# -gt 0 ]]; do
    case $1 in
      --pods)
        show_pods=true
        shift
        ;;
      -*)
        echo "Unknown option: $1"
        echo "Usage: nodepool_summary [--pods] <nodepool-name>"
        return 1
        ;;
      *)
        if [[ -z "$nodepool_name" ]]; then
          nodepool_name="$1"
        else
          echo "Error: Multiple nodepool names provided. Please specify only one."
          return 1
        fi
        shift
        ;;
    esac
  done
  
  if [[ -z "$nodepool_name" ]]; then
    echo "Usage: nodepool_summary [--pods] <nodepool-name>"
    return 1
  fi
  
  echo "=== $nodepool_name Nodepool Summary ==="
  local total_pods=0
  local total_cpu_usage=0
  local total_cpu_capacity=0
  local total_memory_usage=0
  local total_memory_capacity=0

  # Get all nodes for this nodepool
  local nodes=($(kubectl get nodes -l karpenter.sh/nodepool=$nodepool_name -o name | cut -d'/' -f2))
  
  for node_name in "${nodes[@]}"; do
    local pod_count=$(kubectl get pods --all-namespaces --field-selector spec.nodeName=$node_name --no-headers | wc -l)
    
    # Get resource usage
    local top_output=$(kubectl top node $node_name --no-headers 2>/dev/null)
    if [[ -z "$top_output" ]]; then
      echo "$node_name: $pod_count pods, CPU: N/A, Memory: N/A (metrics unavailable)"
      if [[ "$show_pods" == true ]]; then
        echo "  Pods on this node:"
        kubectl get pods --all-namespaces --field-selector spec.nodeName=$node_name -o custom-columns="NAMESPACE:.metadata.namespace,NAME:.metadata.name,CONTROLLER:.metadata.ownerReferences[0].kind,CONTROLLER_NAME:.metadata.ownerReferences[0].name" --no-headers | grep -v "DaemonSet" | while read line; do
          echo "    $line"
        done
      fi
      continue
    fi
    
    local cpu_usage=$(echo $top_output | awk '{print $2}' | sed 's/m//')
    local memory_usage=$(echo $top_output | awk '{print $4}' | sed 's/Mi//')
    
    # Get node capacity
    local cpu_capacity_raw=$(kubectl get node $node_name -o jsonpath='{.status.capacity.cpu}')
    local memory_capacity=$(kubectl get node $node_name -o jsonpath='{.status.capacity.memory}' | sed 's/Ki//')
    local memory_capacity_mi=$((memory_capacity / 1024))
    
    # Convert CPU capacity to millicores (1 core = 1000m)
    local cpu_capacity_mi
    if [[ $cpu_capacity_raw == *"m" ]]; then
      cpu_capacity_mi=$(echo $cpu_capacity_raw | sed 's/m//')
    else
      cpu_capacity_mi=$((cpu_capacity_raw * 1000))
    fi
    
    # Calculate percentages using awk (no bc dependency)
    local cpu_percent=$(awk "BEGIN {printf \"%.1f\", $cpu_usage * 100 / $cpu_capacity_mi}")
    local memory_percent=$(awk "BEGIN {printf \"%.1f\", $memory_usage * 100 / $memory_capacity_mi}")
    
    echo "$node_name: $pod_count pods, CPU: ${cpu_usage}m/${cpu_capacity_mi}m (${cpu_percent}%), Memory: ${memory_usage}Mi/${memory_capacity_mi}Mi (${memory_percent}%)"
    
    # Show pods if requested
    if [[ "$show_pods" == true ]]; then
      echo "  Non-DaemonSet Pods on this node:"
      kubectl get pods --all-namespaces --field-selector spec.nodeName=$node_name -o custom-columns="NAMESPACE:.metadata.namespace,NAME:.metadata.name,CONTROLLER:.metadata.ownerReferences[0].kind,CONTROLLER_NAME:.metadata.ownerReferences[0].name" --no-headers | grep -v "DaemonSet" | while read line; do
        echo "    $line"
      done
      echo ""
    fi
    
    # Accumulate totals
    total_pods=$((total_pods + pod_count))
    total_cpu_usage=$((total_cpu_usage + cpu_usage))
    total_cpu_capacity=$((total_cpu_capacity + cpu_capacity_mi))
    total_memory_usage=$((total_memory_usage + memory_usage))
    total_memory_capacity=$((total_memory_capacity + memory_capacity_mi))
  done

  echo "=== Total ==="
  echo "Nodes: ${#nodes[@]}"
  echo "Total Pods: $total_pods"
  if [[ $total_cpu_capacity -gt 0 ]]; then
    local total_cpu_percent=$(awk "BEGIN {printf \"%.1f\", $total_cpu_usage * 100 / $total_cpu_capacity}")
    local total_memory_percent=$(awk "BEGIN {printf \"%.1f\", $total_memory_usage * 100 / $total_memory_capacity}")
    echo "Total CPU: ${total_cpu_usage}m/${total_cpu_capacity}m (${total_cpu_percent}%)"
    echo "Total Memory: ${total_memory_usage}Mi/${total_memory_capacity}Mi (${total_memory_percent}%)"
  fi
}

export PATH="/usr/local/bin:$PATH"
