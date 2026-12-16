{{/* Имя чарта */}}
{{- define "topbar.name" -}}
{{- default .Chart.Name .Values.nameOverride | trunc 63 | trimSuffix "-" -}}
{{- end -}}

{{/* Полное имя релиза */}}
{{- define "topbar.fullname" -}}
{{- $name := default .Chart.Name .Values.nameOverride -}}
{{- if contains $name .Release.Name -}}
{{- .Release.Name | trunc 63 | trimSuffix "-" -}}
{{- else -}}
{{- printf "%s-%s" .Release.Name $name | trunc 63 | trimSuffix "-" -}}
{{- end -}}
{{- end -}}

{{/* Общие метки */}}
{{- define "topbar.labels" -}}
helm.sh/chart: {{ printf "%s-%s" .Chart.Name .Chart.Version | replace "+" "_" | trunc 63 | trimSuffix "-" }}
{{ include "topbar.selectorLabels" . }}
app.kubernetes.io/version: {{ .Chart.AppVersion | quote }}
app.kubernetes.io/managed-by: {{ .Release.Service }}
{{- end -}}

{{/* Selector-метки. component отделяет поды приложения от возможных вспомогательных:
     без него Service ловит в EndpointSlice всё, что несёт метки релиза. */}}
{{- define "topbar.selectorLabels" -}}
app.kubernetes.io/name: {{ include "topbar.name" . }}
app.kubernetes.io/instance: {{ .Release.Name }}
app.kubernetes.io/component: app
{{- end -}}

{{- define "topbar.secretName" -}}
{{- printf "%s-env" (include "topbar.fullname" .) -}}
{{- end -}}
