// assets/raw/node_modules/eliscript/runtime/errors.mjs
var __eliscript_tdz_ready_0;
var __eliscript_tdz_ready_1;
var reference_error_type = ReferenceError;
__eliscript_tdz_ready_0 = true;
__eliscript_tdz_ready_1 = true;
function tdz(name) {
  return ((__eliscript_value_1) => {
    throw __eliscript_value_1;
  })(new (__eliscript_tdz_ready_0 === true ? reference_error_type : tdz("reference_error_type"))(String("Cannot access '") + String(name) + String("' before initialization")));
}

// assets/raw/node_modules/eliscript/runtime/number-radix.mjs
var __eliscript_tdz_ready_12;
var __eliscript_tdz_ready_13;
var __eliscript_tdz_ready_14;
var __eliscript_tdz_ready_15;
var __eliscript_tdz_ready_16;
var __eliscript_tdz_ready_17;
var __eliscript_truthy = (value) => value !== false && value != null;
var apply_fn = Reflect.apply;
var valueOf = globalThis.Number["prototype"]["valueOf"];
var numberStringBuiltin = globalThis.Number["prototype"]["toString"];
var NumberClass = globalThis.Number;
var create = Object.create;
var integer = globalThis.BigInt;
var View = globalThis.DataView;
var Storage = globalThis.ArrayBuffer;
var setFloat = globalThis.DataView["prototype"]["setFloat64"];
var getWord = globalThis.DataView["prototype"]["getUint32"];
var RangeErrorClass = globalThis.RangeError;
var alphabet = "0123456789abcdefghijklmnopqrstuvwxyz";
var big_zero = 0n;
__eliscript_tdz_ready_12 = true;
var big_one = 1n;
__eliscript_tdz_ready_13 = true;
var big_two = 2n;
__eliscript_tdz_ready_14 = true;
var big_four = 4n;
__eliscript_tdz_ready_15 = true;
var big_32 = 32n;
__eliscript_tdz_ready_16 = true;
var big_52 = 52n;
__eliscript_tdz_ready_17 = true;
function to_number_unary(argument) {
  return +argument;
}
function integerText(value, radix) {
  {
    let base = integer(radix);
    let number = integer(value);
    let text = "";
    let first = true;
    if (number < (__eliscript_tdz_ready_12 === true ? big_zero : tdz("big_zero"))) {
      number = -number;
    }
    while (__eliscript_truthy(first) || !(number === (__eliscript_tdz_ready_12 === true ? big_zero : tdz("big_zero")))) {
      first = false;
      {
        let digit = number % base;
        text = alphabet[NumberClass(digit)] + text, number = number / base;
      }
    }
    if (value < 0) {
      return "-" + text;
    } else {
      return text;
    }
  }
}
function positionalText(value, radix) {
  {
    let view = new View(new Storage(8));
    apply_fn(setFloat, view, [0, value, false]);
    {
      let high = apply_fn(getWord, view, [0, false]);
      let low = apply_fn(getWord, view, [4, false]);
      let exponent = high >>> 20 & 2047;
      let fraction = high & 1048575;
      let negative = high >>> 31;
      let a = integer(fraction) << (__eliscript_tdz_ready_16 === true ? big_32 : tdz("big_32")) | integer(low);
      let b = __eliscript_tdz_ready_15 === true ? big_four : tdz("big_four");
      let below = exponent > 1 && fraction === 0 && low === 0 ? __eliscript_tdz_ready_13 === true ? big_one : tdz("big_one") : __eliscript_tdz_ready_14 === true ? big_two : tdz("big_two");
      let above = __eliscript_tdz_ready_14 === true ? big_two : tdz("big_two");
      if (!(exponent === 0)) {
        a = a - -((__eliscript_tdz_ready_13 === true ? big_one : tdz("big_one")) << (__eliscript_tdz_ready_17 === true ? big_52 : tdz("big_52")));
      }
      a = a << (__eliscript_tdz_ready_14 === true ? big_two : tdz("big_two"));
      if (exponent >= 1075) {
        {
          let shift = integer(exponent - 1075);
          a = a << shift, below = below << shift, above = above << shift;
        }
      } else {
        b = b << integer(exponent === 0 ? 1074 : 1075 - exponent);
      }
      {
        let base = integer(radix);
        let digits = create(null);
        let length = 0;
        let decimal = 0;
        let parity = 0;
        let norm_done = false;
        let loop_done = false;
        if (a < b) {
          while (a < b && !__eliscript_truthy(norm_done)) {
            if (a * (__eliscript_tdz_ready_14 === true ? big_two : tdz("big_two")) > b && a - -above > b) {
              norm_done = true;
            } else {
              a = a * base, below = below * base, above = above * base, decimal = decimal - 1;
            }
          }
        } else {
          while (a >= b * base) {
            b = b * base, decimal = decimal + 1;
          }
        }
        while (!__eliscript_truthy(loop_done)) {
          {
            let digit = NumberClass(a / b);
            a = a % b;
            {
              let lower = a < below;
              let upper = a - -above > b;
              digits[length] = digit;
              length = length + 1, parity = parity * (radix & 1) + digit & 1;
              {
                let twice = a * (__eliscript_tdz_ready_14 === true ? big_two : tdz("big_two"));
                let nearest = twice > b || twice === b && parity === 1;
                if (__eliscript_truthy(nearest) && __eliscript_truthy(upper) || !__eliscript_truthy(nearest) && __eliscript_truthy(lower)) {
                  if (__eliscript_truthy(nearest)) {
                    {
                      let index = length;
                      let carry = true;
                      while (index > 0 && __eliscript_truthy(carry)) {
                        index = index - 1;
                        {
                          let next = digits[index] + 1;
                          if (next === radix) {
                            digits[index] = 0;
                          } else {
                            digits[index] = next;
                            carry = false;
                          }
                        }
                      }
                      if (__eliscript_truthy(carry)) {
                        digits[0] = 1;
                        decimal = decimal + 1;
                      }
                    }
                  }
                  loop_done = true;
                } else {
                  if (length >= 64) {
                    ((__eliscript_value_1) => {
                      throw __eliscript_value_1;
                    })(new RangeErrorClass("number radix formatting did not converge"));
                  }
                  a = a * base, below = below * base, above = above * base;
                }
              }
            }
          }
        }
        while (length > 1 && digits[length - 1] === 0) {
          length = length - 1;
        }
        {
          let text = "";
          if (decimal < 0) {
            {
              let index = 0;
              text = "0.";
              while (index < -1 - decimal) {
                text = text + "0", index = index + 1;
              }
              index = 0;
              while (index < length) {
                text = text + alphabet[digits[index]], index = index + 1;
              }
            }
          } else {
            {
              let places = decimal + 1;
              let count = places > length ? places : length;
              let index = 0;
              while (index < count) {
                if (index === places && places < length) {
                  text = text + ".";
                }
                text = text + (index < length ? alphabet[digits[index]] : "0"), index = index + 1;
              }
            }
          }
          if (!(negative === 0)) {
            return "-" + text;
          } else {
            return text;
          }
        }
      }
    }
  }
}
function numberRadixText(receiver, argument) {
  {
    let value = undefined;
    let failed = false;
    try {
      value = apply_fn(valueOf, receiver, []);
    } catch (_error) {
      failed = true;
    }
    if (__eliscript_truthy(failed)) {
      return apply_fn(numberStringBuiltin, receiver, [argument]);
    } else {
      {
        let radix = 10;
        let invalid_radix = false;
        if (!(argument === undefined)) {
          {
            let converted = to_number_unary(argument);
            radix = !(converted === converted) ? 0 : converted - converted % 1;
            if (radix < 2 || radix > 36 || !(radix === radix)) {
              invalid_radix = true;
            }
          }
        }
        if (__eliscript_truthy(invalid_radix)) {
          return apply_fn(numberStringBuiltin, value, [radix]);
        } else {
          if (radix === 10 || value === 0 || !(value === value) || value === globalThis.Infinity || value === -globalThis.Infinity) {
            return apply_fn(numberStringBuiltin, value, [10]);
          } else {
            if (value % 1 === 0) {
              return integerText(value, radix);
            } else {
              return positionalText(value, radix);
            }
          }
        }
      }
    }
  }
}

// assets/raw/node_modules/eliscript/runtime/array-text.mjs
var __eliscript_tdz_ready_02;
var __eliscript_tdz_ready_18;
var __eliscript_tdz_ready_2;
var __eliscript_tdz_ready_3;
var __eliscript_tdz_ready_4;
var __eliscript_tdz_ready_5;
var __eliscript_tdz_ready_6;
var __eliscript_tdz_ready_7;
var __eliscript_tdz_ready_8;
var __eliscript_tdz_ready_9;
var __eliscript_tdz_ready_10;
var __eliscript_tdz_ready_11;
var __eliscript_tdz_ready_122;
var __eliscript_tdz_ready_132;
var __eliscript_tdz_ready_142;
var __eliscript_tdz_ready_152;
var __eliscript_tdz_ready_162;
var __eliscript_tdz_ready_172;
var __eliscript_tdz_ready_182;
var __eliscript_tdz_ready_19;
var __eliscript_tdz_ready_20;
var __eliscript_tdz_ready_21;
var __eliscript_tdz_ready_22;
var __eliscript_tdz_ready_23;
var __eliscript_truthy2 = (value) => value !== false && value != null;
var apply_fn2 = Reflect.apply;
__eliscript_tdz_ready_02 = true;
var functionCall = globalThis.Function["prototype"]["call"];
__eliscript_tdz_ready_18 = true;
var functionApply = globalThis.Function["prototype"]["apply"];
__eliscript_tdz_ready_2 = true;
var functionBind = globalThis.Function["prototype"]["bind"];
__eliscript_tdz_ready_3 = true;
var define = Object.defineProperty;
__eliscript_tdz_ready_4 = true;
var descriptor = Object.getOwnPropertyDescriptor;
__eliscript_tdz_ready_5 = true;
var prototype = Object.getPrototypeOf;
__eliscript_tdz_ready_6 = true;
var setPrototype = Object.setPrototypeOf;
__eliscript_tdz_ready_7 = true;
var ownKeys = Reflect.ownKeys;
__eliscript_tdz_ready_8 = true;
var hasInstance = globalThis.Symbol.hasInstance;
__eliscript_tdz_ready_9 = true;
var array = Array.isArray;
__eliscript_tdz_ready_10 = true;
var intrinsicJoin = globalThis.Array["prototype"]["join"];
__eliscript_tdz_ready_11 = true;
var intrinsicArrayString = globalThis.Array["prototype"]["toString"];
__eliscript_tdz_ready_122 = true;
var objectString = globalThis.Object["prototype"]["toString"];
__eliscript_tdz_ready_132 = true;
var string = globalThis.String;
__eliscript_tdz_ready_142 = true;
var native_object = globalThis.Object;
__eliscript_tdz_ready_152 = true;
var TypeErrorClass = globalThis.TypeError;
__eliscript_tdz_ready_162 = true;
var primitiveKey = globalThis.Symbol.toPrimitive;
__eliscript_tdz_ready_172 = true;
var weakHas = globalThis.WeakSet["prototype"]["has"];
__eliscript_tdz_ready_182 = true;
var weakAdd = globalThis.WeakSet["prototype"]["add"];
__eliscript_tdz_ready_19 = true;
var weakDelete = globalThis.WeakSet["prototype"]["delete"];
__eliscript_tdz_ready_20 = true;
var active = new globalThis.WeakSet;
__eliscript_tdz_ready_21 = true;
var active_state = { "root": null };
__eliscript_tdz_ready_22 = true;
var no_arguments = Object.freeze([]);
__eliscript_tdz_ready_23 = true;
function typeof_value(value) {
  return typeof value;
}
function to_number_unary2(value) {
  return +value;
}
function instance_of_p(value, target) {
  return value instanceof target;
}
function object_p(value) {
  return (__eliscript_tdz_ready_152 === true ? native_object : tdz("native_object"))(value) === value;
}
function callable_p(value) {
  {
    let type = typeof_value(value);
    return type === "function" || type === "undefined" && !(value === undefined);
  }
}
function cycle() {
  {
    let message = "cyclic array text conversion";
    let error = new (__eliscript_tdz_ready_162 === true ? TypeErrorClass : tdz("TypeErrorClass"))(message);
    error["eliscriptDiagnostic"] = { "format": "eliscript-diagnostic", "code": "ELI-RT0009", "severity": "error", "phase": "runtime", "message": message };
    return ((__eliscript_value_1) => {
      throw __eliscript_value_1;
    })(error);
  }
}
function primitive(value) {
  if (typeof_value(value) === "string" || !__eliscript_truthy2(object_p(value))) {
    return value;
  } else {
    {
      let exotic = value[__eliscript_tdz_ready_172 === true ? primitiveKey : tdz("primitiveKey")];
      if (!(exotic === undefined) && !(exotic === null)) {
        {
          let result = (__eliscript_tdz_ready_02 === true ? apply_fn2 : tdz("apply_fn"))(exotic, value, ["string"]);
          if (!__eliscript_truthy2(object_p(result))) {
            return result;
          } else {
            return ((__eliscript_value_2) => {
              throw __eliscript_value_2;
            })(new (__eliscript_tdz_ready_162 === true ? TypeErrorClass : tdz("TypeErrorClass"))("Cannot convert object to primitive value"));
          }
        }
      } else {
        {
          let index = 0;
          let found = false;
          let output = undefined;
          while (index < 2 && !__eliscript_truthy2(found)) {
            {
              let method = value[index === 0 ? "toString" : "valueOf"];
              if (__eliscript_truthy2(callable_p(method))) {
                {
                  let result = method === (__eliscript_tdz_ready_122 === true ? intrinsicArrayString : tdz("intrinsicArrayString")) && __eliscript_truthy2((__eliscript_tdz_ready_10 === true ? array : tdz("array"))(value)) ? arrayString(value) : (__eliscript_tdz_ready_02 === true ? apply_fn2 : tdz("apply_fn"))(method, value, []);
                  if (!__eliscript_truthy2(object_p(result))) {
                    output = result, found = true;
                  }
                }
              }
            }
            index = index + 1;
          }
          if (__eliscript_truthy2(found)) {
            return output;
          } else {
            return ((__eliscript_value_3) => {
              throw __eliscript_value_3;
            })(new (__eliscript_tdz_ready_162 === true ? TypeErrorClass : tdz("TypeErrorClass"))("Cannot convert object to primitive value"));
          }
        }
      }
    }
  }
}
function text(value) {
  if (typeof_value(value) === "string") {
    return value;
  } else {
    {
      let result = primitive(value);
      if (typeof_value(result) === "symbol") {
        ((__eliscript_value_4) => {
          throw __eliscript_value_4;
        })(new (__eliscript_tdz_ready_162 === true ? TypeErrorClass : tdz("TypeErrorClass"))("Cannot convert a Symbol value to a string"));
      }
      return (__eliscript_tdz_ready_142 === true ? string : tdz("string"))(result);
    }
  }
}
function join(value, separator) {
  {
    let size = to_number_unary2(value["length"]);
    let length = !(size === size) || size <= 0 ? 0 : size >= 9007199254740991 ? 9007199254740991 : size - size % 1;
    let sep = separator === undefined ? "," : typeof_value(separator) === "string" ? separator : text(separator);
    let root = (__eliscript_tdz_ready_22 === true ? active_state : tdz("active_state"))["root"] === null;
    if (__eliscript_truthy2(root)) {
      (__eliscript_tdz_ready_22 === true ? active_state : tdz("active_state"))["root"] = value;
    } else {
      if (value === (__eliscript_tdz_ready_22 === true ? active_state : tdz("active_state"))["root"] || __eliscript_truthy2((__eliscript_tdz_ready_02 === true ? apply_fn2 : tdz("apply_fn"))(__eliscript_tdz_ready_182 === true ? weakHas : tdz("weakHas"), __eliscript_tdz_ready_21 === true ? active : tdz("active"), [value]))) {
        cycle();
      }
      (__eliscript_tdz_ready_02 === true ? apply_fn2 : tdz("apply_fn"))(__eliscript_tdz_ready_19 === true ? weakAdd : tdz("weakAdd"), __eliscript_tdz_ready_21 === true ? active : tdz("active"), [value]);
    }
    return (() => {
      try {
        {
          let result = "";
          let index = 0;
          while (index < length) {
            if (!(index === 0)) {
              result = result + sep;
            }
            {
              let child = value[index];
              if (typeof_value(child) === "string") {
                result = result + child;
              } else {
                if (!(child === null) && !(child === undefined)) {
                  result = result + text(child);
                }
              }
            }
            index = index + 1;
          }
          return result;
        }
      } finally {
        if (__eliscript_truthy2(root)) {
          (__eliscript_tdz_ready_22 === true ? active_state : tdz("active_state"))["root"] = null;
        } else {
          (__eliscript_tdz_ready_02 === true ? apply_fn2 : tdz("apply_fn"))(__eliscript_tdz_ready_20 === true ? weakDelete : tdz("weakDelete"), __eliscript_tdz_ready_21 === true ? active : tdz("active"), [value]);
        }
      }
    })();
  }
}
function arrayString(value) {
  {
    let method = value["join"];
    if (__eliscript_truthy2(callable_p(method))) {
      if (method === (__eliscript_tdz_ready_11 === true ? intrinsicJoin : tdz("intrinsicJoin"))) {
        return join(value, undefined);
      } else {
        return (__eliscript_tdz_ready_02 === true ? apply_fn2 : tdz("apply_fn"))(method, value, []);
      }
    } else {
      return (__eliscript_tdz_ready_02 === true ? apply_fn2 : tdz("apply_fn"))(__eliscript_tdz_ready_132 === true ? objectString : tdz("objectString"), value, []);
    }
  }
}
function argument(args, index) {
  if (index < args["length"]) {
    return args[index];
  } else {
    return;
  }
}
function argumentTail(args, start) {
  {
    let result = [];
    let index = start;
    while (index < args["length"]) {
      (__eliscript_tdz_ready_4 === true ? define : tdz("define"))(result, result["length"], { "value": args[index], "writable": true, "enumerable": true, "configurable": true });
      index = index + 1;
    }
    return result;
  }
}
function joinArguments(first, second) {
  {
    let result = [];
    let first_len = first["length"];
    let total = first["length"] + second["length"];
    let index = 0;
    while (index < total) {
      (__eliscript_tdz_ready_4 === true ? define : tdz("define"))(result, index, { "value": index < first_len ? first[index] : second[index - first_len], "writable": true, "enumerable": true, "configurable": true });
      index = index + 1;
    }
    return result;
  }
}
function collectArguments(...args) {
  return args;
}
function argumentList(value, optional) {
  if (__eliscript_truthy2(optional)) {
    return (__eliscript_tdz_ready_02 === true ? apply_fn2 : tdz("apply_fn"))(__eliscript_tdz_ready_2 === true ? functionApply : tdz("functionApply"), collectArguments, [undefined, value]);
  } else {
    return (__eliscript_tdz_ready_02 === true ? apply_fn2 : tdz("apply_fn"))(collectArguments, undefined, value);
  }
}
function normalized_method_p(method) {
  return method === numberStringBuiltin || method === (__eliscript_tdz_ready_11 === true ? intrinsicJoin : tdz("intrinsicJoin")) || method === (__eliscript_tdz_ready_122 === true ? intrinsicArrayString : tdz("intrinsicArrayString")) || method === (__eliscript_tdz_ready_18 === true ? functionCall : tdz("functionCall")) || method === (__eliscript_tdz_ready_2 === true ? functionApply : tdz("functionApply")) || method === (__eliscript_tdz_ready_3 === true ? functionBind : tdz("functionBind")) || method === (__eliscript_tdz_ready_02 === true ? apply_fn2 : tdz("apply_fn"));
}
function ordinary_call_p(method, receiver) {
  if (method === (__eliscript_tdz_ready_18 === true ? functionCall : tdz("functionCall"))) {
    if (__eliscript_truthy2(normalized_method_p(receiver))) {
      return false;
    } else {
      return callable_p(receiver);
    }
  } else {
    return false;
  }
}
function invoke_ordinary_call(receiver, args) {
  if (args["length"] <= 1) {
    return (__eliscript_tdz_ready_02 === true ? apply_fn2 : tdz("apply_fn"))(receiver, argument(args, 0), __eliscript_tdz_ready_23 === true ? no_arguments : tdz("no_arguments"));
  } else {
    if (args["length"] === 2) {
      return (__eliscript_tdz_ready_02 === true ? apply_fn2 : tdz("apply_fn"))(receiver, argument(args, 0), [argument(args, 1)]);
    } else {
      return (__eliscript_tdz_ready_02 === true ? apply_fn2 : tdz("apply_fn"))(__eliscript_tdz_ready_18 === true ? functionCall : tdz("functionCall"), receiver, args);
    }
  }
}
function dispatch(initial_method, initial_receiver, initial_args) {
  {
    let method = initial_method;
    let receiver = initial_receiver;
    let args = initial_args;
    let done = false;
    let output = undefined;
    while (!__eliscript_truthy2(done)) {
      if (method === numberStringBuiltin) {
        output = numberRadixText(receiver, argument(args, 0)), done = true;
      } else {
        if (method === (__eliscript_tdz_ready_11 === true ? intrinsicJoin : tdz("intrinsicJoin")) && __eliscript_truthy2((__eliscript_tdz_ready_10 === true ? array : tdz("array"))(receiver))) {
          output = join(receiver, argument(args, 0)), done = true;
        } else {
          if (method === (__eliscript_tdz_ready_122 === true ? intrinsicArrayString : tdz("intrinsicArrayString")) && __eliscript_truthy2((__eliscript_tdz_ready_10 === true ? array : tdz("array"))(receiver))) {
            output = arrayString(receiver), done = true;
          } else {
            if ((method === (__eliscript_tdz_ready_18 === true ? functionCall : tdz("functionCall")) || method === (__eliscript_tdz_ready_2 === true ? functionApply : tdz("functionApply"))) && !__eliscript_truthy2(normalized_method_p(receiver))) {
              output = method === (__eliscript_tdz_ready_18 === true ? functionCall : tdz("functionCall")) && __eliscript_truthy2(callable_p(receiver)) ? args["length"] <= 1 ? (__eliscript_tdz_ready_02 === true ? apply_fn2 : tdz("apply_fn"))(receiver, argument(args, 0), __eliscript_tdz_ready_23 === true ? no_arguments : tdz("no_arguments")) : args["length"] === 2 ? (__eliscript_tdz_ready_02 === true ? apply_fn2 : tdz("apply_fn"))(receiver, argument(args, 0), [argument(args, 1)]) : (__eliscript_tdz_ready_02 === true ? apply_fn2 : tdz("apply_fn"))(method, receiver, args) : (__eliscript_tdz_ready_02 === true ? apply_fn2 : tdz("apply_fn"))(method, receiver, args), done = true;
            } else {
              if (method === (__eliscript_tdz_ready_18 === true ? functionCall : tdz("functionCall"))) {
                if (!__eliscript_truthy2(callable_p(receiver))) {
                  output = (__eliscript_tdz_ready_02 === true ? apply_fn2 : tdz("apply_fn"))(method, receiver, args), done = true;
                } else {
                  {
                    let target = receiver;
                    let next_receiver = argument(args, 0);
                    args = argumentTail(args, 1), method = target, receiver = next_receiver;
                  }
                }
              } else {
                if (method === (__eliscript_tdz_ready_2 === true ? functionApply : tdz("functionApply"))) {
                  if (!__eliscript_truthy2(callable_p(receiver))) {
                    output = (__eliscript_tdz_ready_02 === true ? apply_fn2 : tdz("apply_fn"))(method, receiver, args), done = true;
                  } else {
                    {
                      let target = receiver;
                      let next_receiver = argument(args, 0);
                      args = argumentList(argument(args, 1), true), method = target, receiver = next_receiver;
                    }
                  }
                } else {
                  if (method === (__eliscript_tdz_ready_02 === true ? apply_fn2 : tdz("apply_fn"))) {
                    {
                      let target = argument(args, 0);
                      let next_receiver = argument(args, 1);
                      if (!__eliscript_truthy2(callable_p(target))) {
                        output = (__eliscript_tdz_ready_02 === true ? apply_fn2 : tdz("apply_fn"))(method, receiver, args), done = true;
                      } else {
                        args = argumentList(argument(args, 2), false), method = target, receiver = next_receiver;
                      }
                    }
                  } else {
                    if (method === (__eliscript_tdz_ready_3 === true ? functionBind : tdz("functionBind"))) {
                      {
                        let bound = (__eliscript_tdz_ready_02 === true ? apply_fn2 : tdz("apply_fn"))(method, receiver, args);
                        if (!(receiver === numberStringBuiltin) && !(receiver === (__eliscript_tdz_ready_11 === true ? intrinsicJoin : tdz("intrinsicJoin"))) && !(receiver === (__eliscript_tdz_ready_122 === true ? intrinsicArrayString : tdz("intrinsicArrayString"))) && !(receiver === (__eliscript_tdz_ready_18 === true ? functionCall : tdz("functionCall"))) && !(receiver === (__eliscript_tdz_ready_2 === true ? functionApply : tdz("functionApply"))) && !(receiver === (__eliscript_tdz_ready_02 === true ? apply_fn2 : tdz("apply_fn"))) && !(receiver === (__eliscript_tdz_ready_3 === true ? functionBind : tdz("functionBind")))) {
                          output = bound, done = true;
                        } else {
                          {
                            let target = receiver;
                            let bound_receiver = argument(args, 0);
                            let prefix = argumentTail(args, 1);
                            let invoke = (...values) => {
                              return dispatch(target, bound_receiver, joinArguments(prefix, values));
                            };
                            (__eliscript_tdz_ready_4 === true ? define : tdz("define"))(invoke, __eliscript_tdz_ready_9 === true ? hasInstance : tdz("hasInstance"), { "value": (value) => {
                              return instance_of_p(value, target);
                            }, "configurable": true });
                            {
                              let result = (__eliscript_tdz_ready_02 === true ? apply_fn2 : tdz("apply_fn"))(__eliscript_tdz_ready_3 === true ? functionBind : tdz("functionBind"), invoke, [undefined]);
                              let keys = (__eliscript_tdz_ready_8 === true ? ownKeys : tdz("ownKeys"))(bound);
                              let index = 0;
                              (__eliscript_tdz_ready_7 === true ? setPrototype : tdz("setPrototype"))(result, (__eliscript_tdz_ready_6 === true ? prototype : tdz("prototype"))(bound));
                              while (index < keys["length"]) {
                                {
                                  let key = keys[index];
                                  (__eliscript_tdz_ready_4 === true ? define : tdz("define"))(result, key, (__eliscript_tdz_ready_5 === true ? descriptor : tdz("descriptor"))(bound, key));
                                }
                                index = index + 1;
                              }
                              output = result, done = true;
                            }
                          }
                        }
                      }
                    } else {
                      output = (__eliscript_tdz_ready_02 === true ? apply_fn2 : tdz("apply_fn"))(method, receiver, args), done = true;
                    }
                  }
                }
              }
            }
          }
        }
      }
    }
    return output;
  }
}
function d(value, key, ...args) {
  {
    let method = value[key];
    if (method === (__eliscript_tdz_ready_11 === true ? intrinsicJoin : tdz("intrinsicJoin")) && __eliscript_truthy2((__eliscript_tdz_ready_10 === true ? array : tdz("array"))(value))) {
      return join(value, argument(args, 0));
    } else {
      return invokeCapturedArrayText(method, value, args);
    }
  }
}
function invokeCapturedArrayText(method, value, args) {
  if (__eliscript_truthy2(ordinary_call_p(method, value))) {
    return invoke_ordinary_call(value, args);
  } else {
    return dispatch(method, value, args);
  }
}
// assets/raw/node_modules/eliscript/runtime/primitives.mjs
var __eliscript_tdz_ready_03;
var __eliscript_tdz_ready_110;
var __eliscript_tdz_ready_24;
var __eliscript_tdz_ready_32;
var __eliscript_tdz_ready_42;
var __eliscript_tdz_ready_52;
var __eliscript_tdz_ready_62;
var __eliscript_tdz_ready_72;
var __eliscript_tdz_ready_82;
var __eliscript_tdz_ready_92;
var __eliscript_tdz_ready_102;
var __eliscript_tdz_ready_112;
var __eliscript_tdz_ready_123;
var __eliscript_tdz_ready_133;
var __eliscript_tdz_ready_143;
var __eliscript_truthy3 = (value) => value !== false && value != null;
function host_typeof(value) {
  return typeof value;
}
function host_truthy(value) {
  return !!value;
}
function host_add(left, right) {
  return left + right;
}
function host_sub(left, right) {
  return left - right;
}
function host_div(left, right) {
  return left / right;
}
function host_plus(value) {
  return +value;
}
var number_intrinsic = globalThis.Number;
__eliscript_tdz_ready_03 = true;
var bigint_intrinsic = globalThis.BigInt;
__eliscript_tdz_ready_110 = true;
var numeric_apply = globalThis.Reflect.apply;
__eliscript_tdz_ready_24 = true;
var numeric_symbol = globalThis.Symbol.toPrimitive;
__eliscript_tdz_ready_32 = true;
var numeric_error = globalThis.TypeError;
__eliscript_tdz_ready_42 = true;
var numeric_trim = globalThis.String.prototype.trim;
__eliscript_tdz_ready_52 = true;
var numeric_slice = globalThis.String.prototype.slice;
__eliscript_tdz_ready_62 = true;
var numeric_exec = globalThis.RegExp.prototype.exec;
__eliscript_tdz_ready_72 = true;
var imul_intrinsic = globalThis["Math"]["imul"];
__eliscript_tdz_ready_82 = true;
var numeric_radix = /^(?:0[xX][0-9a-fA-F]+|0[oO][0-7]+|0[bB][01]+)$/;
__eliscript_tdz_ready_92 = true;
__eliscript_tdz_ready_102 = true;
__eliscript_tdz_ready_112 = true;
var host_descriptor = (value, key) => Object.getOwnPropertyDescriptor(value, key);
__eliscript_tdz_ready_123 = true;
var host_own = (value, key) => Object.prototype.hasOwnProperty.call(value, key);
__eliscript_tdz_ready_133 = true;
var host_symbol_for = (key) => Symbol.for(key);
__eliscript_tdz_ready_143 = true;
function numericObject(value) {
  {
    let type = host_typeof(value);
    return !(value === null) && (type === "object" || type === "function" || type === "undefined" && !(value === undefined));
  }
}
function numericPrimitive(value) {
  if (!__eliscript_truthy3(numericObject(value))) {
    return value;
  } else {
    {
      let exotic = value[__eliscript_tdz_ready_32 === true ? numeric_symbol : tdz("numeric_symbol")];
      if (!(exotic === undefined) && !(exotic === null)) {
        {
          let result = (__eliscript_tdz_ready_24 === true ? numeric_apply : tdz("numeric_apply"))(exotic, value, ["number"]);
          if (!__eliscript_truthy3(numericObject(result))) {
            return result;
          } else {
            return ((__eliscript_value_1) => {
              throw __eliscript_value_1;
            })(new (__eliscript_tdz_ready_42 === true ? numeric_error : tdz("numeric_error"))("Cannot convert object to primitive value"));
          }
        }
      } else {
        {
          let index = 0;
          let done = false;
          let result = undefined;
          while (index < 2 && !__eliscript_truthy3(done)) {
            {
              let method = value[index === 0 ? "valueOf" : "toString"];
              let type = host_typeof(method);
              if (type === "function" || type === "undefined" && !(method === undefined)) {
                result = (__eliscript_tdz_ready_24 === true ? numeric_apply : tdz("numeric_apply"))(method, value, []);
                if (!__eliscript_truthy3(numericObject(result))) {
                  done = true;
                }
              }
            }
            index = host_add(index, 1);
          }
          if (!__eliscript_truthy3(done)) {
            ((__eliscript_value_2) => {
              throw __eliscript_value_2;
            })(new (__eliscript_tdz_ready_42 === true ? numeric_error : tdz("numeric_error"))("Cannot convert object to primitive value"));
          }
          return result;
        }
      }
    }
  }
}
function toNumber(value) {
  {
    let primitive = numericPrimitive(value);
    if (!(host_typeof(primitive) === "string")) {
      return (__eliscript_tdz_ready_03 === true ? number_intrinsic : tdz("number_intrinsic"))(primitive);
    } else {
      {
        let text = (__eliscript_tdz_ready_24 === true ? numeric_apply : tdz("numeric_apply"))(__eliscript_tdz_ready_52 === true ? numeric_trim : tdz("numeric_trim"), primitive, []);
        if ((__eliscript_tdz_ready_24 === true ? numeric_apply : tdz("numeric_apply"))(__eliscript_tdz_ready_72 === true ? numeric_exec : tdz("numeric_exec"), __eliscript_tdz_ready_92 === true ? numeric_radix : tdz("numeric_radix"), [text]) === null) {
          return (__eliscript_tdz_ready_03 === true ? number_intrinsic : tdz("number_intrinsic"))(primitive);
        } else {
          {
            let first = 2;
            let text_length = text["length"];
            while (first < text_length && text[first] === "0") {
              first = host_add(first, 1);
            }
            if (first === text_length) {
              return 0;
            } else {
              {
                let prefix = text[1];
                let limit = prefix === "x" || prefix === "X" ? 256 : prefix === "b" || prefix === "B" ? 1024 : 342;
                if (__eliscript_truthy3(((a, b) => a > b)(host_sub(text_length, first), limit))) {
                  return host_div(1, 0);
                } else {
                  {
                    let token = host_add((__eliscript_tdz_ready_24 === true ? numeric_apply : tdz("numeric_apply"))(__eliscript_tdz_ready_62 === true ? numeric_slice : tdz("numeric_slice"), text, [0, 2]), (__eliscript_tdz_ready_24 === true ? numeric_apply : tdz("numeric_apply"))(__eliscript_tdz_ready_62 === true ? numeric_slice : tdz("numeric_slice"), text, [first]));
                    return (__eliscript_tdz_ready_03 === true ? number_intrinsic : tdz("number_intrinsic"))((__eliscript_tdz_ready_110 === true ? bigint_intrinsic : tdz("bigint_intrinsic"))(token));
                  }
                }
              }
            }
          }
        }
      }
    }
  }
}
function numeric(value) {
  {
    let type = host_typeof(value);
    if (type === "number" || type === "bigint") {
      return value;
    } else {
      {
        let primitive = numericPrimitive(value);
        let kind = host_typeof(primitive);
        if (kind === "number" || kind === "bigint") {
          return primitive;
        } else {
          if (kind === "string") {
            return toNumber(primitive);
          } else {
            return host_plus(primitive);
          }
        }
      }
    }
  }
}
function implicitNumber(value) {
  if (host_typeof(value) === "number") {
    return value;
  } else {
    {
      let primitive = numericPrimitive(value);
      if (host_typeof(primitive) === "bigint") {
        ((__eliscript_value_3) => {
          throw __eliscript_value_3;
        })(new (__eliscript_tdz_ready_42 === true ? numeric_error : tdz("numeric_error"))("Cannot convert a BigInt value to a number"));
      }
      if (host_typeof(primitive) === "string") {
        return toNumber(primitive);
      } else {
        return host_plus(primitive);
      }
    }
  }
}
function numericDecrement(value) {
  if (typeof value === "number") {
    return value - 1;
  } else {
    {
      let n = implicitNumber(value);
      return n - 1;
    }
  }
}
function numeric_sub_slow(a, b) {
  {
    let na = numeric(a);
    let nb = numeric(b);
    return na - nb;
  }
}
function numeric_mul_slow(a, b) {
  {
    let na = numeric(a);
    let nb = numeric(b);
    return na * nb;
  }
}
function numeric_and_slow(a, b) {
  {
    let na = numeric(a);
    let nb = numeric(b);
    return na & nb;
  }
}
function numeric_ushr_slow(a, b) {
  {
    let na = numeric(a);
    let nb = numeric(b);
    return na >>> nb;
  }
}
function numericSub(a, b) {
  if (typeof a === "number" && typeof b === "number") {
    return a - b;
  } else {
    return numeric_sub_slow(a, b);
  }
}
function numericMul(a, b) {
  if (typeof a === "number" && typeof b === "number") {
    return a * b;
  } else {
    return numeric_mul_slow(a, b);
  }
}
function numericAnd(a, b) {
  if (typeof a === "number" && typeof b === "number") {
    return a & b;
  } else {
    return numeric_and_slow(a, b);
  }
}
function numericUshr(a, b) {
  if (typeof a === "number" && typeof b === "number") {
    return a >>> b;
  } else {
    return numeric_ushr_slow(a, b);
  }
}
function numericCompare(operator, a, b) {
  if (operator === "<") {
    return a < b;
  } else {
    if (operator === "<=") {
      return a <= b;
    } else {
      if (operator === ">") {
        return a > b;
      } else {
        return a >= b;
      }
    }
  }
}
function numeric_relation_slow(operator, left, right) {
  {
    let a = numericPrimitive(left);
    let b = numericPrimitive(right);
    let x = host_typeof(a);
    let y = host_typeof(b);
    if (!(x === "string" && y === "string" || x === "bigint" && y === "string" || x === "string" && y === "bigint")) {
      a = numeric(a);
      b = numeric(b);
    }
    return numericCompare(operator, a, b);
  }
}
function numericRelation(operator, left, right) {
  if (typeof left === "number" && typeof right === "number") {
    if (operator === "<") {
      return left < right;
    } else {
      if (operator === "<=") {
        return left <= right;
      } else {
        if (operator === ">") {
          return left > right;
        } else {
          return left >= right;
        }
      }
    }
  } else {
    return numeric_relation_slow(operator, left, right);
  }
}
function valueType(value) {
  {
    let type = host_typeof(value);
    if (value === null) {
      return "null";
    } else {
      if (!(type === "object") && !(type === "function")) {
        return type;
      } else {
        try {
          {
            let brand = (__eliscript_tdz_ready_123 === true ? host_descriptor : tdz("host_descriptor"))(value, (__eliscript_tdz_ready_143 === true ? host_symbol_for : tdz("host_symbol_for"))("eliscript.value.type"));
            if (__eliscript_truthy3(host_truthy(brand)) && __eliscript_truthy3((__eliscript_tdz_ready_133 === true ? host_own : tdz("host_own"))(brand, "value")) && (brand["value"] === "keyword" || brand["value"] === "symbol")) {
              return brand["value"];
            } else {
              {
                let kind = (__eliscript_tdz_ready_123 === true ? host_descriptor : tdz("host_descriptor"))(value, "kind");
                if (__eliscript_truthy3(host_truthy(kind)) && __eliscript_truthy3((__eliscript_tdz_ready_133 === true ? host_own : tdz("host_own"))(kind, "value"))) {
                  if (kind["value"] === "eliscript/keyword") {
                    return "keyword";
                  } else {
                    if (kind["value"] === "eliscript/symbol") {
                      return "symbol";
                    } else {
                      return type;
                    }
                  }
                } else {
                  return type;
                }
              }
            }
          }
        } catch (ignored) {
          return type;
        }
      }
    }
  }
}
// assets/raw/node_modules/eliscript/runtime/unicode-case-data.mjs
var __eliscript_truthy4 = (value) => value !== false && value != null;
var packed_digits = { "A": 0, "B": 1, "C": 2, "D": 3, "E": 4, "F": 5, "G": 6, "H": 7, "I": 8, "J": 9, "K": 10, "L": 11, "M": 12, "N": 13, "O": 14, "P": 15, "Q": 16, "R": 17, "S": 18, "T": 19, "U": 20, "V": 21, "W": 22, "X": 23, "Y": 24, "Z": 25, "a": 26, "b": 27, "c": 28, "d": 29, "e": 30, "f": 31, "g": 32, "h": 33, "i": 34, "j": 35, "k": 36, "l": 37, "m": 38, "n": 39, "o": 40, "p": 41, "q": 42, "r": 43, "s": 44, "t": 45, "u": 46, "v": 47, "w": 48, "x": 49, "y": 50, "z": 51, "0": 52, "1": 53, "2": 54, "3": 55, "4": 56, "5": 57, "6": 58, "7": 59, "8": 60, "9": 61, "+": 62, "/": 63 };
function packed_word(state) {
  {
    let answer = 0;
    let factor = 1;
    let more = true;
    while (__eliscript_truthy4(more)) {
      {
        let index = state["position"];
        let digit = packed_digits[state["source"][index]];
        state["position"] = index + 1;
        answer = answer + numericMul(numericAnd(digit, 31), factor);
        factor = numericMul(factor, 32), more = numericRelation(">=", digit, 32);
      }
    }
    return answer;
  }
}
function packed_signed(state) {
  {
    let word = packed_word(state);
    let half = numericUshr(word, 1);
    if (numericAnd(word, 1) === 0) {
      return half;
    } else {
      return numericSub(-1, half);
    }
  }
}
function packed_node(state, count) {
  if (count === 0) {
    return null;
  } else {
    {
      let left_count = numericUshr(count, 1);
      let left = packed_node(state, left_count);
      let low = state["end"] + 1 + packed_word(state);
      let high = low + packed_word(state);
      let pattern = state["patterns"][packed_word(state)];
      state["end"] = high;
      return { "low": low, "high": high, "pattern": pattern, "left": left, "right": packed_node(state, numericDecrement(numericSub(count, left_count))) };
    }
  }
}
function packed_root(table) {
  {
    let tree = table["tree"];
    if (!(tree === undefined)) {
      return tree;
    } else {
      {
        let patterns = [];
        let state = { "source": table["source"], "position": 0, "end": 127, "patterns": patterns };
        let count = packed_word(state);
        let index = 0;
        while (numericRelation("<", index, count)) {
          {
            let tag = packed_word(state);
            let first = packed_signed(state);
            let second = numericRelation("<", tag, 16) ? first : packed_signed(state);
            patterns[index] = { "tag": tag, "first": first, "second": second };
          }
          index = index + 1;
        }
        {
          let root = packed_node(state, packed_word(state));
          table["tree"] = root;
          return root;
        }
      }
    }
  }
}
function packed_case(code, ascii, base, override, fallback) {
  if (numericRelation("<", code, 128)) {
    return ascii(code);
  } else {
    {
      let value = override === null ? undefined : packed_lookup(override, code, undefined);
      if (value === undefined) {
        return packed_lookup(base, code, fallback);
      } else {
        return value;
      }
    }
  }
}
function packed_lookup(table, code, fallback) {
  {
    let node = packed_root(table);
    let answer = fallback;
    while (!(node === null)) {
      if (numericRelation("<", code, node["low"])) {
        node = node["left"];
      } else {
        if (numericRelation(">", code, node["high"])) {
          node = node["right"];
        } else {
          if (numericRelation(">=", code, node["low"]) && numericRelation("<=", code, node["high"])) {
            {
              let pattern = node["pattern"];
              let tag = pattern["tag"];
              let odd = numericRelation(">=", tag, 16) && numericAnd(code, 1) === 1;
              let mode = numericRelation("<", tag, 16) ? tag : __eliscript_truthy4(odd) ? numericAnd(numericUshr(tag, 2), 3) : numericAnd(tag, 3);
              let value = __eliscript_truthy4(odd) ? pattern["second"] : pattern["first"];
              answer = mode === 0 ? code : mode === 1 ? value : code + value;
            }
          }
          node = null;
        }
      }
    }
    return answer;
  }
}
var packed_table_0 = { "source": "5ECuuBC3IC/BCyHYABCvOSBACmXC3SCmMCBCiGCmKCikzCCkICwDCDC9ECraC+jVC+hVC4hVC8hVCjNC7MC5MCzMC1MC+0yCC20yCC9MCu2yCCwyyCCo0yCChNClNCu/UCi0yCC6/UCpNCrNCu+UCzNCm0yCC0yyCCpECxNCtEC1NCqxyCCkxyCCoFCSCrCCpCCVC9BC/DC9DC7DCxDC9CCrDCPCrFC/ECOCnHC/FCdC/CCjFCg8FC7mMC5mMCnmMCjmMClmMC3lMCpiMCk8kCCoglCCsuHCwjlCC7kPClkPChkPC/jPCxlPC1DCQC16NC56NC96NCh7NC0ECsFCoGCgICgHC8HCvHC/HCvGC/GCvDCjiOC7iOCpiOCriOC1iOC3iOC1jOC9iOC/iOCpjOCxjOCzjOC5jOC7jOClkOChkOCjkOCzkOCpmOC5kOC7kOCllOC3BCfCzBC1iVCviVC/lOCgDC/5BC/8rCCzr9DC1r9DC3r9DC5r9DC7r9DCjr9DClr9DC986DC/86DCh96DCv86DCl96DCvCCtCC1BCjCjI1BAApBABAWCBGCAADBuBEBAFBEECOGAAHBsBECEGAAIAAJCCECAKDAKFAKCALDAKAAMAANCAOCEECAKEAKCAKDCGCAKDAKBAPFAKAAQBAKAAQBAKAAQBOGAARBQEAASBAKAAQBAKDmBEDQEIAKCBTBAKEIEAAUAAVAAWAAXAAYBBZBAaBAbAAcDAZAAdBAeAAfAAgBAAhBBAiBAAjBAAhBAAkBAAlBCAjBBAmBAAnBCAoBHApBCAqBBArBAAqBDAsBAAqBAAtBABuBAAvBFAwBKAxBAAyBmFAzBrBCEDAKDCOSA0BbA1BAC2BAA3BAQCAA4BAICAA5BAB6BBA7BAA8BDA9BAA+BAA/BBWEAAgCAAhCAAiCAAjCBAkCCAKCAK0BfCAPhCBgBEJ0BECMGAAlCB+CExBlBmCAAnCo6CqBoCCCoC4XF/BikCApCAAqCAArCABsCAAtCAAuCAAvCAAwCBAKuHAxCDAyCQAzCyD0EEAA0CAA1CAA2CAA3CAA4CAA5CF+CEAH6CIF6CKH6CIH6CIF6CKA7CAA6CAA8CAA6CAA9CAA6CAA+CAA6CIH6CIB/CADgDABhDABiDABjDABkDCHlDAHmDAHnDAHoDAHpDAH5BAC6CAAqDAArDBAsDAAtDEAuDBAsDDA6CAAvDAAwDBAxDAAyDEAzDDB6CAA0DAA1DCA2DAA3DIB6CAA2DAA3DAA4DAAiCAA5DAA6DKA6CAA7DAA8DBA9DAA+DEA/DxKAgEhBPhEEAKraZiEm6BvBmCBAKDAjEAAkEBEGGAKCAKKiDEICGEAKMlBlEBAlEFAlEzoesBETaEnEMED8BEKCGCIEEAKECEAAmECSELOEECGCOEaAK8aAnEcvCoEg6TApEAAqEAArEAAsEAAtEAAuEAAvEMAwEAAxEAAyEAAzEAA0EphBZCtmBnB1EoEjB1E7EK2EBO2EBG2EBB2Ej4ByB5B9DVC65CfCgsVfC7BY3EuyehB4E", "tree": undefined };
var packed_table_1 = { "source": "CCAYAADv6pBAADCBl3xBYA", "tree": undefined };
var packed_table_2 = { "source": "CCAYAAI7IAAoGAAlxGAAi6iBCBDCBFAA0sZVA1pYYA", "tree": undefined };
var packed_table_3 = { "source": "UBmFB8EB4wBBwwBBk1CBizBB0wBB8rBVmxBABy5BBk0BBmxBBsEByEB4EBoFBs0CBqzCB2zCB6zCmB/CAApDABmFAC/MADfAD2OAEuoGAFAADABGAAH1FGIpBvBJCCJBBKEAJFCJBBKEAJFBDCAKAADKBDAALBAKAADKCJBBKEAJj42BAMAANAAOABMABPMAQAARAASAAQAAT", "tree": undefined };
var packed_table_4 = { "source": "GBiwBBgwBBk0BBy5BByEB4EQwYAAfAAh9GABBAABACgDADPADKABAAADACKABAAADACPADr42BAEAAF", "tree": undefined };
var packed_table_5 = { "source": "3CCgCSCACtMYACCxHCkNC8MCCC6MC+EC0MC2MC+MCmNCiNCqNCsNC0NCyNC2NCEChGCvDCjIC2iVClKCwiVClMCqECuECoHCsCCqCCgEC+DCQC3DCNCgFCeCgDCgmOCg9rCC/7FC97OCPYAPCzECRCrFCnGC/GC/HC7HC51OC9rQCrkQC4BCgBC0BCt/UCruHCt+UC3hVC5/UC9hVC7hVC9jVCnglCCvyyCCn0yCC90yCC10yCCh0yCCjxyCCzyyCCpxyCCg6BC/CCl0yCCvjlCCt2yCChkzCCwCCuCC2BCkC5FgCWABGAhBuBBBACBEBCODCsBBBAEAEDDAFACBBAGAAHBBIAAHCAJAAKAALAAHBAIAAMBANAAOAAHDANAAPBAQAEBBARAAHBARCAHBARAAHBBSACDBATAAHDAHHAUAAHBAUAAHBAUAQDCQBCAUACBBAVAAWAmBBBAXBQBHAYAAHBAZAAaCAHBAbAAcAAdAIBhJCBDAHIAeGAfBCgBBAhBBBiBBQABIAjBAjBIWBFAkBCAHBAlBAAHCCXAPmBAfAwBgBBJ0BBBAnBAMDC+CBClBoBp6ClBpBBApBFApByWvCqBAFjBzkCAHGqBrBCCrBgK0EBJAsBB+CBJHtBIFtBKHtBIHtBIFtBLGuBIHtBYHtBIHtBIHtBIBtBABvBAAwBLDxBAAwBLBtBAByBMBtBABzBAAlBLB0BAB1BAAwBpJA2BDA3BAA4BGA5BtBP6BTAHyZZ7Bw5BvBoBwBAHBA8BAA9BAA+BCEDBA/BAAgCAAhCAAiCBAHCAHIBjCAiDBICDEAHtqesBBTaBnEMBD8BBKCDBAkCAIBEAHBAlCCCBDSBBAmCAAnCAAoCAApCAAmCBAqCAArCAAsCAAtCAOBBAuCAAvCAAwCACDBAxCAOBBAyCYAHr5VZAlmBnBzCoEjBzC8EK0CBO0CBG0CBB0Cq3ByBhB9EVA65CfAgsVfAgCY1CnyehB2C", "tree": undefined };
var packed_table_6 = { "source": "CCASAADu6pBAADCBr2xBYA", "tree": undefined };
var packed_table_7 = { "source": "DCASAAaAhkzCIpgHAAh6iBBABAADCBFBBAACzrZVA6pYYA", "tree": undefined };
var packed_table_8 = { "source": "BBuwBBwFAA", "tree": undefined };
var packed_table_9 = { "source": "AA", "tree": undefined };
var packed_table_10 = { "source": "DBCVCAVAC4EqBAAKAAEAAFWABeABiGABDAEvGACiBAHBAeEAgDAAqBDACBACDABAAGCBABABCBASAByCABqEAIlFABlBAJoBA34ClBABAAFAACqBABDAgV1CACFAikCKAFqBACCAgC/FAgC1IACFAClBACFACHABGCAdAC0BABGABAADCABGADDACFAEMAFCABGA0DAANAAQMAlDAAEAACJABAADEAGGBACABFAEAACDAFEAEAARfADBAxZzBA24BkHAGDADBAMlBABAAFAAyoetBASdAkElDADDABsCAUFABCA1ZqBABNAGvCAg6TGAMEApgBZAGZAllBvCAgDjBAEjBA0DKABOABGABBABKABOABGABBAjOAACCABpBABIAlmByBANyBA9CVAKVA64C/BAgrV/BAgBYACYAspZ0CABmCABBACAACBACDABLABCCAFABgCABDACHABGABbABDABEABAADGABzKACYABYABeABYABeABYABeABYABeABYABHA05BJABTAGFAlI9BAykCjCAs/BZAGZAGZA", "tree": undefined };
var packed_table_11 = { "source": "DBCBAVACG1QAA4ppBBBCCCcABu1xBYBCYB", "tree": undefined };
var packed_table_12 = { "source": "DBCBAVACK1QAAzvGBBg6iBEBCCCFCBUAB+qZVBKVB6oYYBCYB", "tree": undefined };
var packed_table_13 = { "source": "DBCVACVCA9NoBAAECBEAACBA3P/FAEBAEAAJBABAA7HGAvGAAFAAxBsBABCBACCACBsBAALFAKKABAAjBAAKUAQAAlDHABJABDAhBCBeaA7CKA6BKAEAACAAYXArBCAsBAAHBAFIApB5BA3BCCEHAEAADGAKBANAAPAA6BAAEDAIAAUBAaAACBA5BAAEBAEBACCADAAeBADAALBA5BAAEEABBAEAAUBAWFABAA6BAACCBACAIAAHBALBAeAA9BAAMAAyBAADAA3BCCABAFCABDAHBALBAdAA6BAACAAGAAFBAUBAcBA5BBAEDAIAAUBAdAAoCAAHCABAA6CAACGALIAiDAACIAJCCAFApCBAbEB3BNABEABBAFKABjBAJAAmDDABFABBACBAZBAECAQDANAACBAGAAPAA+CAAgTCAydCAdBAeBAeBAgCBABGAIAACKADAAFAAtBEAzBAAhCBAiBAA2DCAEBAJAAGCA7GBACAA6BCCAFABCCCHAGJACAAnBAAItBACLAUDAwBCCADABAAFAAoBIAMBAgBDACBABCA4BCCAAADCBABA6BHACBAgCFAyCCABMABGAEAAGAADBAyB+BANAAiBkDA9NCBABALCANCANCANBAMEAIBAKAACAACEAxBEABJABAANAAQMAzBgBAr8CBAxDCA9DAAPAAgDfAvBAA1OAAkBDADEAFAA9CFA9CCA24bAAinBFAuIAAiDDABJABAAcDAwCBAOhBAuCAAXCAmDDADBAIAADAAEAAZBAFAA3EBAaRANAAmBHAZKAuBCAwBAACDACBARAAVBAiCFACBACBAMAAIAAjBAALAAzBCCABACBAFBABAAbAAOBAFBABAAkDEAJCA5DAACAAEAAw5TAAzEQA9RPADAAMPAiBAACAApFAAHAAGAALAAjBCCvBAAtBBAjCAAVCAhQAAiHAA1EEAlgBFABpBABIAmSCABBAFDAoBCAEAAlFBA9RDAmBAAaEABAA7JBAYAA0BFAmCKAxBDA7DAA2BOApBAACBAKCAxBDACBACAAEAAKAAyBCAkBEABHA+BAAMBA0BIAKDACAA/CCACCCAAAGAACAA9EAADHAVBA5BBADAAlBGADEAmCFANECOBA1CHACCABAAXAA0CFABAAEBABBAuHDAGBABBAbBA1CHACCBAAAqDCBCFABAAlDCBCDABEAjIIABBAgIBABAAEAAwEDACBAEAAgBJAoBFACDAIAAJFACCAuBMABBAmGCCABABAApGGABFABAAyCVACGABBABBA6DFADCCACBAFABAAoCBADCBhCAA5IBALBA0BEAFCCXAA1mFQAGOAomLLADCAguCEA7BGAJDA8PCAoBBAiPAA/BQAgCBABBANBA8/PDABGABBA+kDBABDA8yEtBACWAgRCAJPACGAeDA0ECA79B2BAExBAIAAOAAWEABOAwqBGABQACGABBABEAF9BAhBAAgFNAwLAA9BDA7PEA+HBAzHAACAAHBAFAAJAAwOGAtDHAv1CEAhgjYAAe/CAgEvHA", "tree": undefined };
var packed_table_14 = { "source": "BBAOvyGOACLAlojBAAz2ZAA0BBAkjDEABAAyTAA4wUBAv3dAACAAHBAFAAJAA", "tree": undefined };
var packed_table_15 = { "source": "CBABCc3gCAA3xEOACLAlojBAA8qZAAaEABAA1KAA0BCA+lBFANEAOBA7ZABhiBEABAAyTAAgMAAjuQLADCAwgDCAoBBAlUBA6vdBAzHAACAAHBAFAAJAA", "tree": undefined };
function packed_ascii_0(code) {
  if (numericRelation("<", code, 97)) {
    return code;
  } else {
    if (numericRelation("<=", code, 122)) {
      return numericSub(code, 32);
    } else {
      return code;
    }
  }
}
function packed_ascii_1(code) {
  return 0;
}
function packed_ascii_2(code) {
  if (numericRelation("<", code, 65)) {
    return code;
  } else {
    if (numericRelation("<=", code, 90)) {
      return code + 32;
    } else {
      return code;
    }
  }
}
function packed_ascii_3(code) {
  if (numericRelation("<", code, 97)) {
    if (numericRelation("<", code, 65)) {
      return 0;
    } else {
      if (numericRelation("<=", code, 90)) {
        return 1;
      } else {
        return 0;
      }
    }
  } else {
    if (numericRelation("<=", code, 122)) {
      return 1;
    } else {
      return 0;
    }
  }
}
function packed_ascii_4(code) {
  if (numericRelation("<", code, 94)) {
    if (numericRelation("<", code, 46)) {
      if (numericRelation("<", code, 39)) {
        return 0;
      } else {
        if (numericRelation("<=", code, 39)) {
          return 1;
        } else {
          return 0;
        }
      }
    } else {
      if (numericRelation("<=", code, 46)) {
        return 1;
      } else {
        if (numericRelation("<", code, 58)) {
          return 0;
        } else {
          if (numericRelation("<=", code, 58)) {
            return 1;
          } else {
            return 0;
          }
        }
      }
    }
  } else {
    if (numericRelation("<=", code, 96)) {
      if (numericAnd(numericSub(code, 94), 1) === 0) {
        return 1;
      } else {
        return 0;
      }
    } else {
      return 0;
    }
  }
}
function unicode_case_data_upper_0_17(code) {
  return packed_case(code, packed_ascii_0, packed_table_0, null, code);
}
function unicode_case_data_upper_0_160(code) {
  return packed_case(code, packed_ascii_0, packed_table_0, packed_table_1, code);
}
function unicode_case_data_upper_0_151(code) {
  return packed_case(code, packed_ascii_0, packed_table_0, packed_table_2, code);
}
function unicode_case_data_upper_1_17(code) {
  return packed_case(code, packed_ascii_1, packed_table_3, null, 0);
}
function unicode_case_data_upper_1_160(code) {
  return packed_case(code, packed_ascii_1, packed_table_3, null, 0);
}
function unicode_case_data_upper_1_151(code) {
  return packed_case(code, packed_ascii_1, packed_table_3, null, 0);
}
function unicode_case_data_upper_2_17(code) {
  return packed_case(code, packed_ascii_1, packed_table_4, null, 0);
}
function unicode_case_data_upper_2_160(code) {
  return packed_case(code, packed_ascii_1, packed_table_4, null, 0);
}
function unicode_case_data_upper_2_151(code) {
  return packed_case(code, packed_ascii_1, packed_table_4, null, 0);
}
function unicode_case_data_lower_0_17(code) {
  return packed_case(code, packed_ascii_2, packed_table_5, null, code);
}
function unicode_case_data_lower_0_160(code) {
  return packed_case(code, packed_ascii_2, packed_table_5, packed_table_6, code);
}
function unicode_case_data_lower_0_151(code) {
  return packed_case(code, packed_ascii_2, packed_table_5, packed_table_7, code);
}
function unicode_case_data_lower_1_17(code) {
  return packed_case(code, packed_ascii_1, packed_table_8, null, 0);
}
function unicode_case_data_lower_1_160(code) {
  return packed_case(code, packed_ascii_1, packed_table_8, null, 0);
}
function unicode_case_data_lower_1_151(code) {
  return packed_case(code, packed_ascii_1, packed_table_8, null, 0);
}
function unicode_case_data_lower_2_17(code) {
  return packed_case(code, packed_ascii_1, packed_table_9, null, 0);
}
function unicode_case_data_lower_2_160(code) {
  return packed_case(code, packed_ascii_1, packed_table_9, null, 0);
}
function unicode_case_data_lower_2_151(code) {
  return packed_case(code, packed_ascii_1, packed_table_9, null, 0);
}
function unicode_case_data_cased_17(code) {
  return packed_case(code, packed_ascii_3, packed_table_10, null, 0);
}
function unicode_case_data_cased_160(code) {
  return packed_case(code, packed_ascii_3, packed_table_10, packed_table_11, 0);
}
function unicode_case_data_cased_151(code) {
  return packed_case(code, packed_ascii_3, packed_table_10, packed_table_12, 0);
}
function unicode_case_data_case_ignorable_17(code) {
  return packed_case(code, packed_ascii_4, packed_table_13, null, 0);
}
function unicode_case_data_case_ignorable_160(code) {
  return packed_case(code, packed_ascii_4, packed_table_13, packed_table_14, 0);
}
function unicode_case_data_case_ignorable_151(code) {
  return packed_case(code, packed_ascii_4, packed_table_13, packed_table_15, 0);
}

// assets/raw/node_modules/eliscript/runtime/unicode-case.mjs
var __eliscript_tdz_ready_04;
var __eliscript_tdz_ready_111;
var __eliscript_tdz_ready_25;
var __eliscript_tdz_ready_33;
var __eliscript_tdz_ready_43;
var __eliscript_tdz_ready_53;
var __eliscript_tdz_ready_63;
var __eliscript_tdz_ready_73;
var __eliscript_tdz_ready_83;
var __eliscript_tdz_ready_93;
var __eliscript_truthy5 = (value) => value !== false && value != null;
var installed = new globalThis.WeakMap;
__eliscript_tdz_ready_04 = true;
var apply_native = Reflect.apply;
__eliscript_tdz_ready_111 = true;
var intrinsic_array_join = globalThis.Array["prototype"]["join"];
__eliscript_tdz_ready_25 = true;
var intrinsic_string = globalThis.String;
__eliscript_tdz_ready_33 = true;
var intrinsic_code_point = intrinsic_string["prototype"]["codePointAt"];
__eliscript_tdz_ready_43 = true;
var intrinsic_from_code_point = intrinsic_string["fromCodePoint"];
__eliscript_tdz_ready_53 = true;
var intrinsic_regexp_exec = globalThis.RegExp["prototype"]["exec"];
__eliscript_tdz_ready_63 = true;
var non_ascii = new globalThis.RegExp("[^\\x00-\\x7f]");
__eliscript_tdz_ready_73 = true;
var ascii_upper = new globalThis.RegExp("[A-Z]");
__eliscript_tdz_ready_83 = true;
var ascii_lower = new globalThis.RegExp("[a-z]");
__eliscript_tdz_ready_93 = true;
function case_pattern_QMARK_(pattern, text) {
  return !((__eliscript_tdz_ready_111 === true ? apply_native : tdz("apply_native"))(__eliscript_tdz_ready_63 === true ? intrinsic_regexp_exec : tdz("intrinsic_regexp_exec"), pattern, [text]) === null);
}
function point(text, index) {
  return (__eliscript_tdz_ready_111 === true ? apply_native : tdz("apply_native"))(__eliscript_tdz_ready_43 === true ? intrinsic_code_point : tdz("intrinsic_code_point"), text, [index]);
}
function characters(code) {
  return (__eliscript_tdz_ready_111 === true ? apply_native : tdz("apply_native"))(__eliscript_tdz_ready_53 === true ? intrinsic_from_code_point : tdz("intrinsic_from_code_point"), __eliscript_tdz_ready_33 === true ? intrinsic_string : tdz("intrinsic_string"), [code]);
}
function tables(version) {
  if (version === 15.1) {
    return { "upper": [unicode_case_data_upper_0_151, unicode_case_data_upper_1_151, unicode_case_data_upper_2_151], "lower": [unicode_case_data_lower_0_151, unicode_case_data_lower_1_151, unicode_case_data_lower_2_151], "cased": unicode_case_data_cased_151, "ignorable": unicode_case_data_case_ignorable_151 };
  } else {
    if (version === 16) {
      return { "upper": [unicode_case_data_upper_0_160, unicode_case_data_upper_1_160, unicode_case_data_upper_2_160], "lower": [unicode_case_data_lower_0_160, unicode_case_data_lower_1_160, unicode_case_data_lower_2_160], "cased": unicode_case_data_cased_160, "ignorable": unicode_case_data_case_ignorable_160 };
    } else {
      if (version === 17) {
        return { "upper": [unicode_case_data_upper_0_17, unicode_case_data_upper_1_17, unicode_case_data_upper_2_17], "lower": [unicode_case_data_lower_0_17, unicode_case_data_lower_1_17, unicode_case_data_lower_2_17], "cased": unicode_case_data_cased_17, "ignorable": unicode_case_data_case_ignorable_17 };
      } else {
        return ((__eliscript_value_1) => {
          throw __eliscript_value_1;
        })(new globalThis.TypeError("Unicode case profile must be 15.1, 16, or 17"));
      }
    }
  }
}
function final_sigma(text, index, before, rules) {
  {
    let result = before;
    let done = false;
    while (before === 1 && !__eliscript_truthy5(done) && numericRelation("<", index, (text ?? []).length)) {
      {
        let code = point(text, index);
        if (rules["ignorable"](code) === 0) {
          done = true;
          if (rules["cased"](code) === 1) {
            result = 0;
          }
        }
        index = index + (numericRelation(">", code, 65535) ? 2 : 1);
      }
    }
    return result;
  }
}
function convert_profile(text, upper, rules) {
  {
    let mapping = rules[__eliscript_truthy5(upper) ? "upper" : "lower"];
    let first_map = mapping[0];
    let second_map = mapping[1];
    let third_map = mapping[2];
    let pieces = [];
    let chunk = "";
    let index = 0;
    let before = 0;
    while (numericRelation("<", index, (text ?? []).length)) {
      {
        let code = point(text, index);
        let step = numericRelation(">", code, 65535) ? 2 : 1;
        let first = first_map(code);
        let second = second_map(code);
        let third = third_map(code);
        if (!__eliscript_truthy5(upper) && code === 931 && final_sigma(text, index + step, before, rules) === 1) {
          first = 962;
        }
        chunk = chunk + characters(first);
        if (second !== 0) {
          chunk = chunk + characters(second);
        }
        if (third !== 0) {
          chunk = chunk + characters(third);
        }
        if (numericRelation(">=", (chunk ?? []).length, 4096)) {
          pieces["push"](chunk);
          chunk = "";
        }
        if (!__eliscript_truthy5(upper) && rules["ignorable"](code) === 0) {
          before = rules["cased"](code);
        }
        index = index + step;
      }
    }
    if (numericRelation(">", (chunk ?? []).length, 0)) {
      pieces["push"](chunk);
    }
    return (__eliscript_tdz_ready_111 === true ? apply_native : tdz("apply_native"))(__eliscript_tdz_ready_25 === true ? intrinsic_array_join : tdz("intrinsic_array_join"), pieces, [""]);
  }
}
function convert(text, upper, rules) {
  if (__eliscript_truthy5(case_pattern_QMARK_(__eliscript_tdz_ready_73 === true ? non_ascii : tdz("non_ascii"), text)) || __eliscript_truthy5(case_pattern_QMARK_(__eliscript_truthy5(upper) ? __eliscript_tdz_ready_93 === true ? ascii_lower : tdz("ascii_lower") : __eliscript_tdz_ready_83 === true ? ascii_upper : tdz("ascii_upper"), text))) {
    return convert_profile(text, upper, rules);
  } else {
    return text;
  }
}
function profile_method(name, upper, rules, string_constructor, function_prototype, type_error) {
  {
    let target = () => {
      return;
    };
    Object.setPrototypeOf(target, function_prototype);
    Object.defineProperty(target, "name", { "value": name, "configurable": true });
    Object.defineProperty(target, "length", { "value": 0, "configurable": true });
    return new globalThis.Proxy(target, { "apply": (ignored, receiver, arguments$) => {
      if (receiver == null) {
        ((__eliscript_value_2) => {
          throw __eliscript_value_2;
        })(new type_error("String.prototype." + name + " called on null or undefined"));
      }
      if (valueType(receiver) === "symbol") {
        ((__eliscript_value_3) => {
          throw __eliscript_value_3;
        })(new type_error("Cannot convert a Symbol value to a string"));
      }
      {
        let text = (__eliscript_tdz_ready_111 === true ? apply_native : tdz("apply_native"))(string_constructor, undefined, [receiver]);
        return convert(text, upper, rules);
      }
    } });
  }
}
function installUnicodeCaseProfile(version, ...arguments$) {
  {
    let rules = tables(version);
    let requested_realm = (arguments$ ?? []).length === 0 ? undefined : arguments$[0];
    let realm = requested_realm === undefined ? globalThis.globalThis : requested_realm;
    if (!(__eliscript_truthy5(realm) && valueType(realm["String"]) === "function" && valueType(realm["Function"]) === "function" && valueType(realm["TypeError"]) === "function")) {
      ((__eliscript_value_4) => {
        throw __eliscript_value_4;
      })(new globalThis.TypeError("Unicode case profile requires a real String realm"));
    }
    {
      let string_constructor = realm["String"];
      let prototype = string_constructor["prototype"];
      let function_prototype = realm["Function"]["prototype"];
      let type_error = realm["TypeError"];
      let previous = (__eliscript_tdz_ready_04 === true ? installed : tdz("installed"))["get"](prototype);
      if (__eliscript_truthy5(previous) && previous["version"] === version) {
        return previous;
      } else {
        {
          let names = ["toUpperCase", "toLowerCase"];
          let index = 0;
          while (numericRelation("<", index, 2)) {
            {
              let descriptor = Object.getOwnPropertyDescriptor(prototype, names[index]);
              if (__eliscript_truthy5(__eliscript_truthy5(descriptor) ? !__eliscript_truthy5(descriptor["configurable"]) : !__eliscript_truthy5(Object.isExtensible(prototype)))) {
                ((__eliscript_value_5) => {
                  throw __eliscript_value_5;
                })(new type_error("Unicode case profile cannot replace a fixed String method"));
              }
            }
            index = index + 1;
          }
          {
            let upper = profile_method("toUpperCase", true, rules, string_constructor, function_prototype, type_error);
            let lower = profile_method("toLowerCase", false, rules, string_constructor, function_prototype, type_error);
            let state = Object.freeze({ "version": version, "upper": upper, "lower": lower });
            Object.defineProperty(prototype, "toUpperCase", { "value": upper, "writable": true, "enumerable": false, "configurable": true });
            Object.defineProperty(prototype, "toLowerCase", { "value": lower, "writable": true, "enumerable": false, "configurable": true });
            (__eliscript_tdz_ready_04 === true ? installed : tdz("installed"))["set"](prototype, state);
            return state;
          }
        }
      }
    }
  }
}
installUnicodeCaseProfile(17);

// assets/raw/reader.mjs
var __eliscript_truthy6 = (value) => value !== false && value != null;
function noteURL(prefix, id) {
  return String(prefix) + String("/n/") + String(globalThis["encodeURIComponent"](id));
}
function tagURL(prefix, tag) {
  return String(prefix) + String("/?filter=%2B") + String(globalThis["encodeURIComponent"](tag));
}
function prefixURL(prefix, seq) {
  return String(prefix) + String("/?prefix=") + String(globalThis["encodeURIComponent"](seq));
}
function selectTab(tab) {
  if (__eliscript_truthy6(["tree", "table", "reader", "search"]["includes"](tab))) {
    return tab;
  } else {
    return "tree";
  }
}
function element(doc, tag, text) {
  {
    let node = doc["createElement"](tag);
    if (__eliscript_truthy6(text)) {
      node["textContent"] = text;
    }
    return node;
  }
}
function modifiedClick(event) {
  return ((__eliscript_value_1) => __eliscript_truthy6(__eliscript_value_1) ? __eliscript_value_1 : ((__eliscript_value_2) => __eliscript_truthy6(__eliscript_value_2) ? __eliscript_value_2 : ((__eliscript_value_3) => __eliscript_truthy6(__eliscript_value_3) ? __eliscript_value_3 : event["altKey"])(event["shiftKey"]))(event["metaKey"]))(event["ctrlKey"]);
}
function noteLink(doc, note, prefix, openNote) {
  {
    let link = element(doc, "a", null);
    let sequence = element(doc, "span", note["sequence"]);
    let title = element(doc, "span", note["title"]);
    sequence["setAttribute"]("class", "denote-sequence");
    title["setAttribute"]("class", "denote-note-title");
    if (__eliscript_truthy6(note["sequence"]) && numericRelation(">", (note["sequence"] ?? []).length, 0)) {
      link["append"](sequence);
    }
    link["append"](title);
    link["href"] = noteURL(prefix, note["id"]);
    link["addEventListener"]("click", (event) => {
      if (!__eliscript_truthy6(modifiedClick(event))) {
        event["preventDefault"]();
        return openNote(note["id"], "", true);
      } else {
        return null;
      }
    });
    return link;
  }
}
function metadataValue(value) {
  if (__eliscript_truthy6(value) && numericRelation(">", (value ?? []).length, 0)) {
    return value;
  } else {
    return "—";
  }
}
function metadataFields(note, body, frontmatter) {
  {
    let pairs = [["identifier", note["id"]], ["sequence", metadataValue(note["sequence"])], ["tags", String("[") + String(d(note["tags"], "join", ", ")) + String("]")], ["modified", metadataValue(note["modified"])], ["filename", metadataValue(note["filename"])]];
    globalThis.Array["from"](body["querySelectorAll"]("p"))["slice"](0, 4)["forEach"]((paragraph) => {
      {
        let text = paragraph["textContent"]["trim"]();
        if (__eliscript_truthy6(/^:[A-Z][A-Z_]*:/["test"](text))) {
          globalThis.Array["from"](text["matchAll"](/:([A-Z][A-Z_]*):([\s\S]*?)(?=:[A-Z][A-Z_]*:|$)/g))["forEach"]((match) => {
            return pairs["push"]([match[1]["toLowerCase"](), metadataValue(match[2]["trim"]())]);
          });
          return paragraph["remove"]();
        } else {
          return null;
        }
      }
    });
    if (__eliscript_truthy6(frontmatter)) {
      pairs["push"]([String("front matter · ") + String(frontmatter["format"]), frontmatter["source"]]);
    }
    return pairs;
  }
}
function safeURL(value, base) {
  try {
    return ["http:", "https:", "mailto:", "tel:"]["includes"](new globalThis.URL(value, base)["protocol"]);
  } catch (_error) {
    return false;
  }
}
function sanitiseBody(body) {
  body["querySelectorAll"]("script,style,iframe,object,embed,form,link,meta,base,template")["forEach"]((node) => {
    return node["remove"]();
  });
  return body["querySelectorAll"]("*")["forEach"]((node) => {
    if (!(node["namespaceURI"] === "http://www.w3.org/1999/xhtml")) {
      node["remove"]();
    }
    globalThis.Array["from"](node["attributes"])["forEach"]((attribute) => {
      {
        let name = attribute["name"]["toLowerCase"]();
        if (__eliscript_truthy6(name["startsWith"]("on")) || __eliscript_truthy6(["srcdoc", "style", "srcset", "is"]["includes"](name))) {
          return node["removeAttribute"](attribute["name"]);
        } else {
          return null;
        }
      }
    });
    return ["href", "src", "xlink:href", "action", "formaction", "poster", "background"]["forEach"]((name) => {
      {
        let value = node["getAttribute"](name);
        if (__eliscript_truthy6(value) && !__eliscript_truthy6(safeURL(value, body["ownerDocument"]["baseURI"]))) {
          return node["removeAttribute"](name);
        } else {
          return null;
        }
      }
    });
  });
}
function renderLinkedMetadata(doc, pairs, note, prefix, options) {
  {
    let opts = ((__eliscript_value_4) => __eliscript_truthy6(__eliscript_value_4) ? __eliscript_value_4 : {})(options);
    let details = element(doc, "details", null);
    let fields = element(doc, "dl", null);
    let seq = note["sequence"];
    let hasSeq = ((__eliscript_value_5) => __eliscript_truthy6(__eliscript_value_5) ? numericRelation(">", (seq ?? []).length, 0) : __eliscript_value_5)(seq);
    let tags = ((__eliscript_value_6) => __eliscript_truthy6(__eliscript_value_6) ? __eliscript_value_6 : [])(note["tags"]);
    details["open"] = !(opts["open"] === false);
    if (__eliscript_truthy6(opts["className"])) {
      details["setAttribute"]("class", opts["className"]);
    }
    pairs["forEach"]((pair) => {
      {
        let label = pair[0];
        let value = pair[1];
        let dd = element(doc, "dd", null);
        if (label === "sequence" && __eliscript_truthy6(hasSeq)) {
          {
            let link = element(doc, "a", seq);
            link["href"] = prefixURL(prefix, seq);
            dd["append"](link);
          }
        } else {
          if (label === "tags" && numericRelation(">", (tags ?? []).length, 0)) {
            dd["append"]("[");
            tags["forEach"]((tag, index) => {
              if (numericRelation(">", index, 0)) {
                dd["append"](", ");
              }
              {
                let link = element(doc, "a", tag);
                link["href"] = tagURL(prefix, tag);
                return dd["append"](link);
              }
            });
            dd["append"]("]");
          } else {
            dd["textContent"] = value === undefined ? "—" : String(value);
          }
        }
        return fields["append"](element(doc, "dt", label), dd);
      }
    });
    details["append"](element(doc, "summary", ((__eliscript_value_7) => __eliscript_truthy6(__eliscript_value_7) ? __eliscript_value_7 : "Metadata")(opts["summary"])), fields);
    return details;
  }
}
function renderReader(doc, panel, data, prefix, openNote, notes, presentation) {
  panel["replaceChildren"]();
  {
    let crumbs = null;
    let body = element(doc, "div", null);
    let backlinks = element(doc, "section", null);
    let note = data["note"];
    crumbs = presentation["renderBreadcrumbs"](doc, [{ "label": "Library" }]["concat"](data["breadcrumbs"]["map"]((ancestor) => {
      return { "label": ancestor["title"], "identifier": ancestor["sequence"], "href": noteURL(prefix, ancestor["id"]), "onActivate": (_event) => {
        return openNote(ancestor["id"], "", true);
      } };
    }), [{ "label": __eliscript_truthy6(note["sequence"]) && numericRelation(">", (note["sequence"] ?? []).length, 0) ? note["sequence"] : "Unsequenced", "current": true }]), { "label": "Ancestors", "className": "denote-reader-crumbs" });
    body["innerHTML"] = data["html"];
    sanitiseBody(body);
    body["setAttribute"]("class", "denote-prose");
    body["querySelectorAll"]("a[data-denote-id]")["forEach"]((link) => {
      {
        let target = ((__eliscript_value_8) => __eliscript_truthy6(__eliscript_value_8) ? __eliscript_value_8 : [])(notes)["find"]((candidate) => {
          return candidate["id"] === link["getAttribute"]("data-denote-id");
        });
        if (__eliscript_truthy6(target) && (link["textContent"] === target["id"] || link["textContent"] === target["filename"] || __eliscript_truthy6(link["textContent"]["startsWith"]("denote:")))) {
          return link["textContent"] = target["title"];
        } else {
          return null;
        }
      }
    });
    body["addEventListener"]("click", (event) => {
      if (!__eliscript_truthy6(modifiedClick(event))) {
        {
          let link = event["target"]["closest"]("a[data-denote-id]");
          if (__eliscript_truthy6(link)) {
            event["preventDefault"]();
            return openNote(link["getAttribute"]("data-denote-id"), new globalThis.URL(link["href"])["hash"], true);
          } else {
            return null;
          }
        }
      } else {
        return null;
      }
    });
    backlinks["setAttribute"]("class", "denote-backlinks");
    backlinks["append"](element(doc, "h3", "Linked references"));
    data["backlinks"]["forEach"]((linked) => {
      return backlinks["append"](noteLink(doc, linked, prefix, openNote));
    });
    {
      let heading = element(doc, "h1", note["title"]);
      let seq = note["sequence"];
      let hasSeq = ((__eliscript_value_9) => __eliscript_truthy6(__eliscript_value_9) ? numericRelation(">", (seq ?? []).length, 0) : __eliscript_value_9)(seq);
      let sequence = element(doc, __eliscript_truthy6(hasSeq) ? "a" : "span", __eliscript_truthy6(hasSeq) ? seq : "Unsequenced");
      let metadata = renderLinkedMetadata(doc, metadataFields(note, body, data["frontmatter"]), note, prefix, { "summary": "Note metadata", "className": "denote-metadata", "open": true });
      if (__eliscript_truthy6(hasSeq)) {
        sequence["href"] = prefixURL(prefix, seq);
      }
      heading["setAttribute"]("class", "denote-reader-heading");
      heading["setAttribute"]("tabindex", "-1");
      sequence["setAttribute"]("class", "denote-sequence");
      return panel["append"](crumbs, sequence, heading, metadata, body, backlinks);
    }
  }
}
// assets/raw/ux.mjs
var __eliscript_truthy7 = (value) => value !== false && value != null;
function validateIndex(index) {
  return ((__eliscript_value_1) => __eliscript_truthy7(__eliscript_value_1) ? ((__eliscript_value_2) => __eliscript_truthy7(__eliscript_value_2) ? ((__eliscript_value_3) => __eliscript_truthy7(__eliscript_value_3) ? index["notes"]["every"]((note) => {
    return ((__eliscript_value_4) => __eliscript_truthy7(__eliscript_value_4) ? ((__eliscript_value_5) => __eliscript_truthy7(__eliscript_value_5) ? ((__eliscript_value_6) => __eliscript_truthy7(__eliscript_value_6) ? ((__eliscript_value_7) => __eliscript_truthy7(__eliscript_value_7) ? globalThis.Array["isArray"](note["tags"]) : __eliscript_value_7)(typeof note.sequence === "string") : __eliscript_value_6)(typeof note.title === "string") : __eliscript_value_5)(typeof note.id === "string") : __eliscript_value_4)(note);
  }) : __eliscript_value_3)(globalThis.Array["isArray"](index["views"])) : __eliscript_value_2)(globalThis.Array["isArray"](index["notes"])) : __eliscript_value_1)(index);
}
function installUX(doc, prefix, state, openNote, refresh, runtime) {
  {
    let win = doc["defaultView"];
    let root = doc["getElementById"]("denote-app");
    let workspace = runtime["workspace"]["createWorkspace"]({ "window": win, "root": root, "panes": ["list"]["map"]((name) => {
      return { "name": name, "button": doc["getElementById"](String("denote-toggle-") + String(name)), "attribute": String("data-") + String(name) + String("-collapsed"), "storageKey": String("denote-sidebar:") + String(prefix) + String(":") + String(name) };
    }) });
    let menu = runtime["commandMenu"]["createCommandMenu"]({ "document": doc, "dialog": doc["getElementById"]("denote-palette"), "input": doc["getElementById"]("denote-palette-query"), "results": doc["getElementById"]("denote-palette-results"), "trigger": doc["getElementById"]("denote-command-trigger"), "closeButton": doc["getElementById"]("denote-palette-close"), "items": () => {
      return state["notes"];
    }, "search": (note, query) => {
      return (String(note["title"]) + String(" ") + String(note["sequence"]) + String(" ") + String(d(note["tags"], "join", " ")))["toLowerCase"]()["includes"](query["toLowerCase"]());
    }, "renderItem": (note) => {
      {
        let button = element(doc, "button", null);
        let sequence = element(doc, "span", ((__eliscript_value_8) => __eliscript_truthy7(__eliscript_value_8) ? __eliscript_value_8 : "—")(note["sequence"]));
        sequence["setAttribute"]("class", "denote-sequence");
        button["append"](sequence, element(doc, "span", note["title"]));
        return button;
      }
    }, "onSelect": (note) => {
      return openNote(note["id"], "", true);
    }, "emptyMessage": "No matching notes." });
    state["workspace"] = workspace;
    state["commandMenu"] = menu;
    {
      let library = doc["getElementById"]("denote-library");
      let libraryToggle = doc["getElementById"]("denote-toggle-library");
      let setLibraryOpen = null;
      setLibraryOpen = (open) => {
        root["setAttribute"]("data-library-collapsed", __eliscript_truthy7(open) ? "false" : "true");
        if (__eliscript_truthy7(libraryToggle)) {
          libraryToggle["setAttribute"]("aria-expanded", __eliscript_truthy7(open) ? "true" : "false");
        }
        if (__eliscript_truthy7(open)) {
          {
            let filterInput = doc["getElementById"]("denote-filter");
            if (__eliscript_truthy7(filterInput)) {
              return filterInput["focus"]();
            } else {
              return null;
            }
          }
        } else {
          return null;
        }
      };
      if (__eliscript_truthy7(library) && __eliscript_truthy7(libraryToggle)) {
        libraryToggle["addEventListener"]("click", () => {
          return setLibraryOpen(root["getAttribute"]("data-library-collapsed") === "true");
        });
        doc["addEventListener"]("keydown", (event) => {
          if (event["key"] === "Escape" && root["getAttribute"]("data-library-collapsed") === "false") {
            setLibraryOpen(false);
            return libraryToggle["focus"]();
          } else {
            return null;
          }
        });
        doc["addEventListener"]("click", (event) => {
          {
            let target = event["target"];
            if (root["getAttribute"]("data-library-collapsed") === "false" && __eliscript_truthy7(target) && !__eliscript_truthy7(library["contains"](target)) && !__eliscript_truthy7(libraryToggle["contains"](target))) {
              return setLibraryOpen(false);
            } else {
              return null;
            }
          }
        });
      }
    }
    {
      let displayMenu = doc["getElementById"]("denote-theme");
      let themeButtons = doc["querySelectorAll"]("[data-theme-choice]");
      let fontButtons = doc["querySelectorAll"]("[data-font-choice]");
      let applyTheme = null;
      let applyFont = null;
      applyTheme = (value) => {
        {
          let next = value === "dark" ? "dark" : "light";
          runtime["mobile"]["setTheme"](next, root);
          themeButtons["forEach"]((button) => {
            {
              let selected = button["getAttribute"]("data-theme-choice") === next;
              button["setAttribute"]("aria-checked", __eliscript_truthy7(selected) ? "true" : "false");
              return button["setAttribute"]("aria-pressed", __eliscript_truthy7(selected) ? "true" : "false");
            }
          });
          try {
            return win["localStorage"]["setItem"]("denote-theme", next);
          } catch (_error) {
            return null;
          }
        }
      };
      applyFont = (value) => {
        {
          let next = value === "sans" ? "sans" : "serif";
          root["setAttribute"]("data-font", next);
          fontButtons["forEach"]((button) => {
            {
              let selected = button["getAttribute"]("data-font-choice") === next;
              button["setAttribute"]("aria-checked", __eliscript_truthy7(selected) ? "true" : "false");
              return button["setAttribute"]("aria-pressed", __eliscript_truthy7(selected) ? "true" : "false");
            }
          });
          try {
            return win["localStorage"]["setItem"]("denote-font", next);
          } catch (_error) {
            return null;
          }
        }
      };
      {
        let savedTheme = "light";
        let savedFont = "serif";
        try {
          savedTheme = ((__eliscript_value_9) => __eliscript_truthy7(__eliscript_value_9) ? __eliscript_value_9 : "light")(win["localStorage"]["getItem"]("denote-theme"));
        } catch (_error) {}
        try {
          savedFont = ((__eliscript_value_10) => __eliscript_truthy7(__eliscript_value_10) ? __eliscript_value_10 : "serif")(win["localStorage"]["getItem"]("denote-font"));
        } catch (_error) {}
        applyTheme(savedTheme);
        applyFont(savedFont);
      }
      themeButtons["forEach"]((button) => {
        return button["addEventListener"]("click", () => {
          return applyTheme(button["getAttribute"]("data-theme-choice"));
        });
      });
      fontButtons["forEach"]((button) => {
        return button["addEventListener"]("click", () => {
          return applyFont(button["getAttribute"]("data-font-choice"));
        });
      });
      if (__eliscript_truthy7(displayMenu)) {
        doc["addEventListener"]("keydown", (event) => {
          if (event["key"] === "Escape" && __eliscript_truthy7(displayMenu["open"])) {
            displayMenu["open"] = false;
            displayMenu["removeAttribute"]("open");
            {
              let trigger = displayMenu["querySelector"]("summary");
              if (__eliscript_truthy7(trigger)) {
                return trigger["focus"]();
              } else {
                return null;
              }
            }
          } else {
            return null;
          }
        });
        doc["addEventListener"]("click", (event) => {
          if (__eliscript_truthy7(displayMenu["open"]) && __eliscript_truthy7(event["target"]) && !__eliscript_truthy7(displayMenu["contains"](event["target"]))) {
            displayMenu["open"] = false;
            return displayMenu["removeAttribute"]("open");
          } else {
            return null;
          }
        });
      }
    }
    {
      let resizer = doc["getElementById"]("denote-list-resizer");
      let applyWidth = null;
      let clampWidth = null;
      let currentWidth = 340;
      clampWidth = (value) => {
        return Math["max"](220, Math["min"](600, value));
      };
      applyWidth = (value) => {
        {
          let next = clampWidth(value);
          currentWidth = next;
          root["style"]["setProperty"]("--denote-list-width", String(next) + String("px"));
          if (__eliscript_truthy7(resizer)) {
            resizer["setAttribute"]("aria-valuenow", String(next));
          }
          try {
            return win["localStorage"]["setItem"]("denote-list-width", String(next));
          } catch (_error) {
            return null;
          }
        }
      };
      {
        let stored = null;
        try {
          stored = win["localStorage"]["getItem"]("denote-list-width");
        } catch (_error) {}
        if (__eliscript_truthy7(stored)) {
          {
            const __eliscript_value_11 = globalThis["Number"](stored);
            {
              let parsed = __eliscript_value_11;
              if (__eliscript_truthy7(parsed) && numericRelation(">", parsed, 0)) {
                applyWidth(parsed);
              }
            }
          }
        }
      }
      if (__eliscript_truthy7(resizer)) {
        resizer["addEventListener"]("keydown", (event) => {
          {
            let key = event["key"];
            if (key === "ArrowLeft") {
              event["preventDefault"]();
              return applyWidth(numericSub(currentWidth, 20));
            } else {
              if (key === "ArrowRight") {
                event["preventDefault"]();
                return applyWidth(currentWidth + 20);
              } else {
                return null;
              }
            }
          }
        });
        resizer["addEventListener"]("pointerdown", (event) => {
          event["preventDefault"]();
          resizer["setAttribute"]("data-dragging", "true");
          {
            let onMove = null;
            let onUp = null;
            onMove = (moveEvent) => {
              {
                let rect = root["getBoundingClientRect"]();
                return applyWidth(Math["round"](numericSub(moveEvent["clientX"], rect["left"])));
              }
            };
            onUp = () => {
              resizer["removeAttribute"]("data-dragging");
              doc["removeEventListener"]("pointermove", onMove);
              doc["removeEventListener"]("pointerup", onUp);
              return doc["removeEventListener"]("pointercancel", onUp);
            };
            doc["addEventListener"]("pointermove", onMove);
            doc["addEventListener"]("pointerup", onUp);
            return doc["addEventListener"]("pointercancel", onUp);
          }
        });
      }
    }
    doc["getElementById"]("denote-refresh")["addEventListener"]("click", refresh);
    return { "workspace": workspace, "commandMenu": menu };
  }
}
export {
  installUX,
  validateIndex
};

//# debugId=9CF5FAFEF3DB9A0964756E2164756E21
//# sourceMappingURL=ux.mjs.map
