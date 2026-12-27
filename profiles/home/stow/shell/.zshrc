# If you come from bash you might have to change your $PATH.
# export PATH=$HOME/bin:/usr/local/bin:$PATH

# Path to your oh-my-zsh installation.
export ZSH="/home/gabisonfire/.oh-my-zsh"
export KUBE_EDITOR=vim
export VISUAL=vim
export EDITOR=$VISUAL
# Set name of the theme to load --- if set to "random", it will
# load a random theme each time oh-my-zsh is loaded, in which case,
# to know which specific one was loaded, run: echo $RANDOM_THEME
# See https://github.com/ohmyzsh/ohmyzsh/wiki/Themes
ZSH_THEME="dieter"

# Which plugins would you like to load?
# Standard plugins can be found in $ZSH/plugins/
# Custom plugins may be added to $ZSH_CUSTOM/plugins/
# Example format: plugins=(rails git textmate ruby lighthouse)
# Add wisely, as too many plugins slow down shell startup.
plugins=(
	git
	kubectl
	colorize
	docker
	helm
	pip
	ssh-agent
	sudo
	kubectx
)
zstyle :omz:plugins:ssh-agent agent-forwarding on

source $ZSH/oh-my-zsh.sh
eval "$(starship init zsh)"

autoload -U colors; colors
#RPROMPT='%{$fg[blue]%}($ZSH_KUBECTL_PROMPT)%{$reset_color%}'

source <(talosctl completion zsh)
source /usr/share/fzf/key-bindings.zsh
source /usr/share/fzf/completion.zsh
source <(velero completion zsh)
#[[ -s /etc/profile.d/autojump.zsh ]] && source /etc/profile.d/autojump.zsh

alias vi=vim
alias ssh="ssh -A"
alias ytmp3='yt-dlp -f "bestaudio/best" --extract-audio --no-playlist --audio-quality 320K --audio-format mp3 -o "%(title)s.%(ext)s"'

function movemouse() {
LENGTH=100
DELAY=2
local -a marks=( '/' '-' '\' '|' )
echo "Moving mouse"
while true
do
	#ANGLE=$(shuf -i 90-360 -n 1)
	xdotool mousemove_relative --polar 90 $LENGTH
	printf '%s\r' "${marks[i++ % ${#marks[@]}]}"
	sleep $DELAY
	xdotool mousemove_relative --polar 270 $LENGTH
	sleep $DELAY
done
}

export PATH="$PATH:/home/gabisonfire/.dotnet/tools"
export PATH=/home/gabisonfire/.local/bin:$PATH
export PATH=/home/gabisonfire/go/bin:$PATH

timezsh() {
  shell=${1-$SHELL}
  for i in $(seq 1 10); do time $shell -i -c exit; done
}

alias src="source ~/.zshrc"
alias srce="cursor ~/.zshrc"
alias ncdu="ncdu --exclude-kernfs"
alias pacman-update="sudo pacman -Syu --noconfirm && sudo reboot now"


# Unity CLI
case ":${PATH}:" in *:"$HOME/.local/bin":*) ;; *) export PATH="$HOME/.local/bin:$PATH" ;; esac
