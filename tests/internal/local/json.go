package local

import (
	"fmt"
	"sort"
)

// ValueError marks a verification failure whose message is safe to print.
type ValueError struct {
	Message string
}

func (e ValueError) Error() string { return e.Message }

// Failf returns a ValueError with a formatted, redaction-safe message.
func Failf(format string, args ...any) error {
	return ValueError{Message: fmt.Sprintf(format, args...)}
}

// Object is a decoded JSON object with lenient, zero-value accessors.
type Object map[string]any

func (o Object) Str(key string) string {
	value, _ := o[key].(string)
	return value
}

func (o Object) Flag(key string) bool {
	value, _ := o[key].(bool)
	return value
}

func (o Object) List(key string) []any {
	value, _ := o[key].([]any)
	return value
}

func (o Object) Obj(key string) Object {
	value, _ := o[key].(map[string]any)
	return value
}

func (o Object) Objects(key string) []Object {
	var result []Object
	for _, item := range o.List(key) {
		if obj, ok := item.(map[string]any); ok {
			result = append(result, obj)
		}
	}
	return result
}

// Strings returns the sorted string renderings of a list value.
func (o Object) Strings(key string) []string {
	items := o.List(key)
	result := make([]string, 0, len(items))
	for _, item := range items {
		result = append(result, fmt.Sprint(item))
	}
	sort.Strings(result)
	return result
}
