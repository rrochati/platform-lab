{{- define "prescaling.labels" -}}
app.kubernetes.io/name: prescaling-exporter
app.kubernetes.io/instance: {{ .Release.Name }}
app.kubernetes.io/part-of: platform-lab
{{- end }}

{{- define "prescaling.selector" -}}
app.kubernetes.io/name: prescaling-exporter
app.kubernetes.io/instance: {{ .Release.Name }}
{{- end }}
